-- Score Preview (Предпросчёт)
-- Shows how many points the selected cards will score before you press Play.
--
-- How it works. Nothing about jokers is written down in this mod. When the selection,
-- the card order or the jokers change, the mod plays the hand "on paper": it remembers
-- the whole table (the run state G.GAME, every card, every card area, the blind, the
-- deck), moves the selected cards into the play area the way Play does, and calls the
-- game's own scoring function (G.FUNCS.evaluate_play). Every joker, vanilla or from
-- another mod, does exactly what it does in a real hand: retriggers, Baron, steel cards
-- held in hand, DNA copies, Blueprint, card order. Then the mod reads the score and puts
-- everything back as it was.
--
-- While the paper hand runs, nothing reaches the screen or the outside: the event queue
-- (animations, money, sounds) is switched off, unlocks / stats / high scores are not
-- recorded, cards are not destroyed, Balatro Duo sends nothing to the partner. Cards the
-- paper hand creates (a DNA copy, for example) are deleted afterwards.
--
-- Chance effects (Lucky cards, Bloodstone, Misprint...) come from the run's seed, so the
-- paper hand can know exactly what will happen. The other setting shows the worst and the
-- best case instead: every chance fails, every chance succeeds.

local MOD = SMODS.current_mod

ScorePreview = ScorePreview or {}
local SP = ScorePreview

SP.TIME_CAP = 0.25     -- seconds one paper hand may take before it is given up
SP.MIN_GAP = 0.05      -- seconds between two recomputes
SP.DRAG_GAP = 0.15     -- the same while a card or joker is being dragged
SP.RECHECK = 0.2       -- seconds after a change, one more count (see Game:update)
SP.in_sim = false
SP.dirty = 0           -- bumped when something changes that the signature cannot see
SP.result = nil        -- what is shown: {kind='score'|'hidden'|'error'|'slow', lo, hi, exact, sig}
SP.stats = { runs = 0, sims = 0, max_ms = 0, last_ms = 0, errors = 0, timeouts = 0 }

local function ru()
  return G.SETTINGS and G.SETTINGS.language == 'ru'
end

local function L(en, ru_text)
  return ru() and ru_text or en
end

local function dbg(fmt, ...)
  if MOD.config.debug and sendDebugMessage then
    sendDebugMessage(string.format(fmt, ...), 'ScorePreview')
  end
end

------------------------------------------------------------------- remembering the table

-- Tables that never change during a hand (card prototypes, atlases): kept as references.
local FROZEN

local function build_frozen()
  FROZEN = {}
  for _, pool in ipairs({ G.P_CENTERS, G.P_CARDS, G.P_BLINDS, G.P_SEALS, G.P_TAGS, G.P_STAKES,
                          G.ASSET_ATLAS, G.ANIMATION_ATLAS }) do
    if type(pool) == 'table' then
      FROZEN[pool] = true
      for _, v in pairs(pool) do
        if type(v) == 'table' then FROZEN[v] = true end
      end
    end
  end
  for _, t in ipairs({ G, _G, G.P_CENTER_POOLS, G.C, G.SETTINGS, G.PROFILES, SMODS, G.ARGS }) do
    if type(t) == 'table' then FROZEN[t] = true end
  end
end

-- A value that is kept as a plain reference: not a table, an object (cards, areas,
-- sprites, the blind: anything with a class), or a frozen table.
local function leaf(v)
  return type(v) ~= 'table' or getmetatable(v) ~= nil or FROZEN[v]
end

-- Remembers every key of t, and of every plain table inside it.
local function snap(t, seen, out)
  local kv = {}
  for k, v in pairs(t) do
    kv[k] = v
    if type(v) == 'table' and not seen[v] and not leaf(v) then
      seen[v] = true
      snap(v, seen, out)
    end
  end
  out[#out + 1] = { t, kv }
end

-- runtime fields of Steamodded that a hand writes to
local SMODS_KEYS = {
  'last_hand', 'last_hand_score', 'last_hand_oneshot', 'displayed_hand', 'displaying_scoring',
  'hand_debuff_source', 'post_prob', 'debuff_text', 'dollars_changed', 'ease_dollars_calc',
  'extra_enhancement_calc_in_progress', 'skip_destroy_calc', 'cards_to_draw', 'drawn_cards',
  'draw_queued', 'currently_used_consumable',
}

local function card_areas()
  local list, seen = {}, {}
  local function add(a)
    if type(a) == 'table' and a.cards and not seen[a] then seen[a] = true; list[#list + 1] = a end
  end
  for _, a in ipairs({ G.play, G.hand, G.deck, G.discard, G.jokers, G.consumeables, G.vouchers }) do add(a) end
  if SMODS and SMODS.get_card_areas then
    for _, kind in ipairs({ 'jokers', 'playing_cards' }) do
      local ok, t = pcall(SMODS.get_card_areas, kind)
      if ok and type(t) == 'table' then for _, a in ipairs(t) do add(a) end end
    end
  end
  return list
end

local function take_snapshot()
  if not FROZEN then build_frozen() end
  local seen, out = {}, {}
  local function root(t)
    if type(t) == 'table' and not seen[t] and not FROZEN[t] then
      seen[t] = true
      snap(t, seen, out)
    end
  end
  local function card(c)
    root(c)
    if c.children then
      for _, s in pairs(c.children) do
        if type(s) == 'table' and s.sprite_pos then root(s) end
      end
    end
  end
  root(G.GAME)
  root(G.GAME.blind)
  root(G.GAME.selected_back)
  for _, a in ipairs(card_areas()) do
    root(a.cards); root(a.highlighted); root(a.config)
    for _, c in ipairs(a.cards) do card(c) end
  end
  if G.playing_cards then
    root(G.playing_cards)
    for _, c in ipairs(G.playing_cards) do card(c) end
  end
  if SMODS and SMODS.Scoring_Parameters then
    for _, p in pairs(SMODS.Scoring_Parameters) do root(p) end
  end
  local s = {}
  if SMODS then for _, k in ipairs(SMODS_KEYS) do s[k] = SMODS[k] end end
  return {
    out = out, smods = s,
    g = { hand_chips = hand_chips, mult = mult, percent = percent, percent_delta = percent_delta,
          playing_card = G.playing_card },
  }
end

local function restore(snapshot)
  local out = snapshot.out
  for i = #out, 1, -1 do
    local t, kv = out[i][1], out[i][2]
    for k in pairs(t) do
      if kv[k] == nil then t[k] = nil end
    end
    for k, v in pairs(kv) do
      if rawget(t, k) ~= v then t[k] = v end
    end
  end
  local g = snapshot.g
  hand_chips, mult, percent, percent_delta = g.hand_chips, g.mult, g.percent, g.percent_delta
  G.playing_card = g.playing_card
  if SMODS then
    for _, k in ipairs(SMODS_KEYS) do SMODS[k] = snapshot.smods[k] end
    if SMODS.enh_cache and SMODS.enh_cache.clear then SMODS.enh_cache:clear() end
  end
end

------------------------------------------------------------------- the quiet world

local function noop() end

local saved_stubs = {}

local function stub(tbl, key, fn)
  if type(tbl) ~= 'table' then return end
  saved_stubs[#saved_stubs + 1] = { tbl, key, rawget(tbl, key) }
  rawset(tbl, key, fn)
end

local function remove_stubs()
  for i = #saved_stubs, 1, -1 do
    local s = saved_stubs[i]
    rawset(s[1], s[2], s[3])
  end
  saved_stubs = {}
end

-- rand: nil = the real seed, 'hi' = every chance succeeds, 'lo' = every chance fails
local function install_stubs(rand)
  -- no events: no animations, no sounds, no money, nothing later
  stub(G.E_MANAGER, 'add_event', noop)
  for _, name in ipairs({
    'play_sound', 'attention_text', 'play_area_status_text', 'card_eval_status_text',
    'update_hand_text', 'highlight_card', 'delay', 'draw_card', 'juice_card',
    'check_for_unlock', 'inc_career_stat', 'check_and_set_high_score', 'unlock_card', 'discover_card',
    'ease_dollars', 'ease_hands_played', 'ease_discard', 'ease_chips', 'ease_ante', 'ease_background_colour',
  }) do
    if type(_G[name]) == 'function' then stub(_G, name, noop) end
  end
  stub(Moveable, 'juice_up', noop)
  if rawget(Card, 'juice_up') then stub(Card, 'juice_up', noop) end
  if Blind and rawget(Blind, 'juice_up') then stub(Blind, 'juice_up', noop) end
  if Blind and rawget(Blind, 'wiggle') then stub(Blind, 'wiggle', noop) end
  if SMODS and SMODS.juice_up_blind then stub(SMODS, 'juice_up_blind', noop) end
  -- cards are never really destroyed by a paper hand
  stub(Card, 'start_dissolve', noop)
  stub(Card, 'shatter', noop)
  stub(Card, 'remove', noop)
  -- new cards are noted, to be deleted afterwards
  local init = Card.init
  stub(Card, 'init', function(self, ...)
    init(self, ...)
    SP.new_cards[#SP.new_cards + 1] = self
  end)
  -- Balatro Duo: its own hand counter and the network stay out of it
  if type(DUO_on_hand) == 'function' then
    stub(_G, 'DUO_on_hand', function(cur, amt) return cur + amt end)
  end
  if type(DUO) == 'table' then
    if DUO.send then stub(DUO, 'send', noop) end
    if DUO.log then stub(DUO, 'log', noop) end
    if DUO.toast then stub(DUO, 'toast', noop) end
  end
  if rand then
    local real = pseudorandom
    local hi = rand == 'hi'
    stub(_G, 'pseudorandom', function(seed, min, max)
      if type(seed) == 'string' then pseudoseed(seed) end -- the seed moves on as it would
      if min and max then return hi and max or min end
      return hi and 0 or 0.999999999
    end)
    SP._real_pseudorandom = real
  end
end

------------------------------------------------------------------- the paper hand

local function lt(a, b)
  local ok, r = pcall(function() return a < b end)
  return ok and r
end

local function played_cards()
  local played = {}
  for _, c in ipairs(G.hand.highlighted) do played[#played + 1] = c end
  table.sort(played, function(a, b) return a.T.x < b.T.x end)
  return played
end

-- One paper hand. Returns ok, score (or the error text).
local function paper_hand(rand)
  local played = played_cards()
  local t0 = love.timer.getTime()
  local snapshot = take_snapshot()
  local t_snap = love.timer.getTime()
  SP.new_cards = {}
  install_stubs(rand)
  SP.in_sim = true
  local deadline = t0 + SP.TIME_CAP
  local old_hook, old_mask, old_count = debug.gethook()
  debug.sethook(function()
    if love.timer.getTime() > deadline then error('SP_TIMEOUT', 0) end
  end, '', 20000)

  local ok, res = xpcall(function()
    -- what Play does before the scoring: the cards leave the hand for the play area,
    -- one hand is used up
    local in_play = {}
    for _, c in ipairs(played) do in_play[c] = true end
    local rest = {}
    for _, c in ipairs(G.hand.cards) do if not in_play[c] then rest[#rest + 1] = c end end
    for i = #G.hand.cards, 1, -1 do G.hand.cards[i] = nil end
    for i, c in ipairs(rest) do G.hand.cards[i] = c end
    for i = #G.hand.highlighted, 1, -1 do G.hand.highlighted[i] = nil end
    for _, c in ipairs(played) do
      G.play.cards[#G.play.cards + 1] = c
      c.area = G.play
      c.highlighted = false
      c.base.times_played = (c.base.times_played or 0) + 1
    end
    G.GAME.blind.triggered = false
    G.GAME.current_round.hands_left = G.GAME.current_round.hands_left - 1

    G.FUNCS.evaluate_play()

    if SMODS and SMODS.last_hand_score ~= nil then return SMODS.last_hand_score end
    return hand_chips * mult
  end, function(e)
    if e == 'SP_TIMEOUT' then return e end
    return debug.traceback(tostring(e), 2)
  end)

  if old_hook then debug.sethook(old_hook, old_mask, old_count) else debug.sethook() end
  local t_eval = love.timer.getTime()
  SP.in_sim = false
  remove_stubs()

  -- delete the cards the paper hand made, without any of the game's own reactions
  local old_del = G.in_delete_run
  G.in_delete_run = true
  for _, c in ipairs(SP.new_cards) do pcall(Card.remove, c) end
  G.in_delete_run = old_del
  SP.new_cards = {}

  restore(snapshot)

  local t_end = love.timer.getTime()
  local ms = (t_end - t0) * 1000
  SP.stats.sims = SP.stats.sims + 1
  SP.stats.last_ms = ms
  SP.stats.parts = string.format('snap %.1f eval %.1f restore %.1f entries %d',
    (t_snap - t0) * 1000, (t_eval - t_snap) * 1000, (t_end - t_eval) * 1000, #snapshot.out)
  if ms > SP.stats.max_ms then SP.stats.max_ms = ms end
  return ok, res
end

------------------------------------------------------------------- when to recompute

local function face_down()
  for _, c in ipairs(G.hand.highlighted) do
    if c.facing == 'back' then return true end
  end
  for _, j in ipairs(G.jokers and G.jokers.cards or {}) do
    if j.facing == 'back' then return true end
  end
  return false
end

local function can_preview()
  return MOD.config.enabled ~= false
    and G.STAGE == G.STAGES.RUN and G.STATE == G.STATES.SELECTING_HAND
    and G.GAME and G.GAME.blind and G.hand and G.play and G.jokers and G.FUNCS.evaluate_play
    and #G.hand.highlighted > 0 and #G.play.cards == 0
    and not G.OVERLAY_MENU
    and not (type(DUO) == 'table' and DUO.view) -- Balatro Duo: looking at the partner's screen
end

-- a cheap fingerprint of everything a player can change before pressing Play
local function signature()
  local p = { tostring(MOD.config.random), SP.dirty, tostring(G.GAME.dollars),
    G.GAME.current_round.hands_left, G.GAME.current_round.discards_left,
    tostring(G.GAME.blind.disabled), tostring(G.GAME.blind.name), '|' }
  for _, c in ipairs(G.hand.cards) do
    p[#p + 1] = c.highlighted and ('h' .. c.sort_id) or c.sort_id
  end
  p[#p + 1] = '|'
  for _, j in ipairs(G.jokers.cards) do p[#p + 1] = j.sort_id end
  p[#p + 1] = '|'
  for _, j in ipairs(G.consumeables and G.consumeables.cards or {}) do p[#p + 1] = j.sort_id end
  return table.concat(p, ',')
end

function SP.compute()
  SP.stats.runs = SP.stats.runs + 1
  local sig = signature()
  if face_down() then
    SP.result = { kind = 'hidden', sig = sig }
    return SP.result
  end
  local runs = MOD.config.random == 2 and { false, 'lo', 'hi' } or { false }
  local lo, hi, exact
  for _, rand in ipairs(runs) do
    local ok, s = paper_hand(rand or nil)
    if not ok then
      if s == 'SP_TIMEOUT' then
        SP.stats.timeouts = SP.stats.timeouts + 1
        SP.result = { kind = 'slow', sig = sig }
      else
        SP.stats.errors = SP.stats.errors + 1
        if sendWarnMessage then sendWarnMessage('paper hand failed: ' .. tostring(s), 'ScorePreview') end
        SP.result = { kind = 'error', sig = sig }
      end
      return SP.result
    end
    if not rand then exact = s end
    if lo == nil or lt(s, lo) then lo = s end
    if hi == nil or lt(hi, s) then hi = s end
  end
  SP.result = { kind = 'score', lo = lo, hi = hi, exact = exact, range = #runs > 1, sig = sig }
  dbg('preview %s (lo %s hi %s) in %.1f ms', tostring(exact), tostring(lo), tostring(hi), SP.stats.last_ms)
  return SP.result
end

-- something changed that the signature cannot see (a Tarot on a card, a Planet, an
-- edition): recompute
local function bump() if not SP.in_sim then SP.dirty = SP.dirty + 1 end end

local function after(tbl, key)
  local orig = tbl[key]
  if type(orig) ~= 'function' then return end
  tbl[key] = function(...)
    local r = { orig(...) }
    bump()
    return unpack(r)
  end
end

for _, k in ipairs({ 'set_ability', 'set_edition', 'set_seal', 'use_consumeable', 'add_to_deck', 'remove_from_deck' }) do
  after(Card, k)
end
do
  local orig = level_up_hand
  function level_up_hand(...)
    orig(...)
    bump()
  end
  local orig_debuff = Card.set_debuff
  function Card:set_debuff(...)
    local before = self.debuff
    orig_debuff(self, ...)
    if self.debuff ~= before then bump() end
  end
end

------------------------------------------------------------------- on screen

local function fmt(n)
  local ok, s = pcall(number_format, n)
  if ok and s then return s end
  return tostring(n)
end

local function beats(n)
  local ok, r = pcall(function() return G.GAME.chips + n >= G.GAME.blind.chips end)
  return ok and r
end

local function remove_box()
  if SP.box then SP.box:remove(); SP.box = nil end
  SP.shown = nil
end

local function show(res)
  local text, colour
  if res.kind == 'hidden' then
    text, colour = '?', G.C.UI.TEXT_LIGHT
  elseif res.kind == 'slow' then
    text, colour = L('too long to count', 'слишком долго считать'), G.C.UI.TEXT_INACTIVE
  elseif res.kind == 'error' then
    text, colour = L('cannot count', 'не удалось посчитать'), G.C.UI.TEXT_INACTIVE
  elseif res.range and lt(res.lo, res.hi) then
    text = fmt(res.lo) .. ' - ' .. fmt(res.hi)
    colour = beats(res.lo) and G.C.GREEN or (beats(res.hi) and G.C.FILTER or G.C.UI.TEXT_LIGHT)
  else
    text = fmt(res.exact or res.lo)
    colour = beats(res.exact or res.lo) and G.C.GREEN or G.C.UI.TEXT_LIGHT
  end
  local key = text .. tostring(colour)
  if SP.box and SP.shown == key then return end
  remove_box()
  local scale = math.min(0.8, 0.8 * 13 / math.max(#text, 1))
  SP.box = UIBox {
    definition = { n = G.UIT.ROOT, config = { align = 'cm', colour = G.C.CLEAR }, nodes = {
      { n = G.UIT.R, config = { align = 'cm', padding = 0.08, r = 0.1, colour = { 0, 0, 0, 0.35 } }, nodes = {
        { n = G.UIT.R, config = { align = 'cm' }, nodes = {
          { n = G.UIT.T, config = { text = L('This hand will score', 'Эта рука даст'), scale = 0.32, colour = G.C.UI.TEXT_LIGHT, shadow = true } },
        } },
        { n = G.UIT.R, config = { align = 'cm', id = 'spreview_score' }, nodes = {
          { n = G.UIT.T, config = { text = text, scale = scale, colour = colour, shadow = true } },
        } },
      } },
    } },
    -- above the play area, which is empty while you pick cards (its lower part is under
    -- the hand); Strong: appears in place instead of sliding in
    config = { align = 'cm', offset = { x = 0, y = -1.7 }, major = G.play, bond = 'Strong' },
  }
  SP.shown = key
end

local game_update_ref = Game.update
function Game:update(dt)
  game_update_ref(self, dt)
  local ok, err = pcall(function()
    if not can_preview() then
      SP.result = nil
      remove_box()
      return
    end
    local sig = signature()
    local now = love.timer.getTime()
    if not SP.result or SP.result.sig ~= sig then
      local gap = (G.CONTROLLER and G.CONTROLLER.dragging and G.CONTROLLER.dragging.target) and SP.DRAG_GAP or SP.MIN_GAP
      if now - (SP.last_t or 0) >= gap then
        SP.last_t = now
        SP.compute()
        -- some jokers update their numbers on the next frames (Steel Joker counts steel
        -- cards in its own update): count once more a moment later
        SP.recheck_at = now + SP.RECHECK
      end
    elseif SP.recheck_at and now >= SP.recheck_at then
      SP.recheck_at = nil
      SP.last_t = now
      SP.compute()
    end
    if SP.result then show(SP.result) end
  end)
  if not ok then
    SP.in_sim = false
    remove_stubs()
    if sendErrorMessage then sendErrorMessage('update failed: ' .. tostring(err), 'ScorePreview') end
  end
end

------------------------------------------------------------------- Config tab

MOD.config_tab = function()
  local names = { L('Exact', 'Точно'), L('Worst and best', 'Худший и лучший') }
  local cur = MOD.config.random
  if type(cur) ~= 'number' or cur < 1 or cur > #names then cur = 1 end
  G.FUNCS.spreview_set_random = function(args) MOD.config.random = args.to_key end
  local function note(text)
    return { n = G.UIT.R, config = { align = 'cm', padding = 0.03 }, nodes = {
      { n = G.UIT.T, config = { text = text, scale = 0.3, colour = G.C.UI.TEXT_LIGHT } },
    } }
  end
  return { n = G.UIT.ROOT, config = { align = 'cm', padding = 0.1, r = 0.1, colour = G.C.BLACK, minw = 8 }, nodes = {
    { n = G.UIT.R, config = { align = 'cm', padding = 0.05 }, nodes = {
      create_toggle({ label = L('Show the score preview', 'Показывать предпросчёт'), ref_table = MOD.config, ref_value = 'enabled', w = 5 }),
    } },
    { n = G.UIT.R, config = { align = 'cm', padding = 0.05 }, nodes = {
      create_option_cycle({ label = L('Chance effects', 'Случайные эффекты'), options = names, current_option = cur,
        opt_callback = 'spreview_set_random', w = 4.5, scale = 0.8, colour = G.C.RED }),
    } },
    note(L('Exact: what will really happen with this run\'s seed.', 'Точно: что на самом деле выпадет в этом забеге.')),
    note(L('Worst and best: every chance fails / every chance succeeds.', 'Худший и лучший: все шансы не сработали / все сработали.')),
    note(L('Green: the hand is enough to beat the blind.', 'Зелёный: этой руки хватит, чтобы пройти блайнд.')),
  } }
end
