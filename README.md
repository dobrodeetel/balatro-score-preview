# Предпросчёт / Score Preview

Мод для [Balatro](https://www.playbalatro.com/): показывает, сколько очков даст выбранная рука,
**до того** как вы нажмёте «Играть руку».

*English version below.*

## Что делает

Выберите карты, и над рукой появится число: «Эта рука даст 128 712». Оно пересчитывается, когда вы
выбираете другие карты, меняете их порядок, переставляете или продаёте джокеров, используете Таро
или планету. Зелёное число значит, что этой руки хватит, чтобы пройти блайнд.

**Считает сама игра, а не таблица в моде.** Мод разыгрывает руку «на бумаге»: запоминает весь стол,
перекладывает выбранные карты в зону розыгрыша, как это делает «Играть», и запускает настоящий
подсчёт игры. Потом читает результат и возвращает всё как было. Поэтому учитывается всё, что
учитывает игра:

- любые джокеры, **в том числе из других модов**;
- порядок карт и джокеров (Фотография, Чертёж, Мозговой штурм, «Ещё разок»);
- карты, оставшиеся в руке: стальные, Барон, красные печати;
- ДНК: копия карты попадает в руку до подсчёта и тоже даёт очки;
- уровни рук, издания, улучшения, печати, ослабления от босса (Кремень, Глаз, Рот, Психик, Рука).

Во время пробного розыгрыша ничего не происходит по-настоящему: нет анимаций, звуков, денег,
разбитых карт, достижений и статистики. Balatro Duo ничего не отправляет напарнику.

## Случайные эффекты

Счастливые карты, Кровавый камень, Опечатка и прочие шансы берутся из сида забега, поэтому мод
может знать точный результат. В настройках два режима:

| Режим | Что показывает |
|---|---|
| **Точно** (по умолчанию) | что на самом деле выпадет при этом розыгрыше |
| **Худший и лучший** | «от – до»: все шансы не сработали / все сработали. Жёлтое число значит, что пройти блайнд можно, только если повезёт |

## Настройки

Steamodded → **Моды → Score Preview → Config**: «Показывать предпросчёт» (вкл/выкл) и
«Случайные эффекты» (Точно / Худший и лучший).

## Установка

Нужны [Steamodded](https://github.com/Steamodded/smods) и Lovely.

1. Скопируйте папку мода в `%APPDATA%\Balatro\Mods\ScorePreview`. В ней должны лежать
   `ScorePreview.json`, `ScorePreview.lua` и `config.lua`.
2. Запустите игру.

С Balatro Duo мод работает у каждого игрока сам по себе. Ставить его нужно тем, кто хочет видеть число.

## Ограничения

- **Крюк** сбрасывает 2 случайные карты из руки уже после нажатия «Играть». Предпросчёт этого не
  учитывает и считает с теми картами, что лежат в руке сейчас.
- Если карта или джокер лежат рубашкой вверх, вместо числа показывается «?».
- Мод другого автора может делать во время подсчёта что-то, о чём игра не знает (писать в свои
  переменные). Такое при пробном розыгрыше не откатится. С обычными джокерами из модов проблем быть
  не должно.
- Один пробный розыгрыш с 28 джокерами занимает около 20 мс. В режиме «Худший и лучший» розыгрышей
  три. Считается только в момент изменения, а не каждый кадр. Если розыгрыш идёт дольше 0,25 с, он
  прерывается, и мод пишет «слишком долго считать».

## Как проверено

Бот играет 10 рук на одном сиде с 28 джокерами (ДНК, Барон, Мим, Чертёж, Мозговой штурм,
Фотография, Кровавый камень, Опечатка, Космический джокер, Маска Мидаса, Вампир и др.), картами со
сталью, стеклом, удачей и печатями. Он переставляет джокеров и делает карту в руке стальной между
руками. Результат: 10 из 10 точных совпадений с настоящим счётом, настоящий счёт всегда внутри
«худший – лучший». Каждый пробный розыгрыш проверяется так: состояние игры до и после одинаковое,
лишних карт, спрайтов и событий не остаётся. Вместе с Balatro Duo (2 окна, Steamodded, джокеры,
общий банк): 48 из 48 проверок Duo, ошибок нет.

---

# Score Preview

A [Balatro](https://www.playbalatro.com/) mod that shows how many points the selected cards will
score **before** you press Play.

## What it does

Select cards and a number appears above your hand: "This hand will score 128,712". It updates when
you change the selection, reorder cards or jokers, sell a joker, or use a Tarot or Planet. Green means
the hand is enough to beat the blind.

**The game counts, not a table inside the mod.** The mod plays the hand "on paper": it remembers the
whole table, moves the selected cards into the play area the way Play does, runs the game's own
scoring, reads the result and puts everything back. So everything the game counts is counted: any
joker **including modded ones**, card and joker order, held cards (Steel, Baron, Red Seals), DNA copies,
hand levels, editions, enhancements, seals, boss blind effects.

Nothing really happens during the paper hand: no animations, sounds, money, broken cards, unlocks or
stats, and Balatro Duo sends nothing to the partner.

## Chance effects

Chances come from the run's seed, so the mod can know the exact outcome. **Exact** (default) shows what
will really happen. **Worst and best** shows a range: every chance fails / every chance succeeds. Yellow
means you beat the blind only if you get lucky.

## Install

Needs [Steamodded](https://github.com/Steamodded/smods) and Lovely. Copy the mod folder to
`%APPDATA%\Balatro\Mods\ScorePreview` and start the game. Settings: Mods → Score Preview → Config.

## Limits

- **The Hook** discards 2 random held cards after you press Play. The preview does not include that.
- Face-down cards or jokers show "?".
- A mod that keeps its own state outside the game's tables is not rolled back after a paper hand.
- One paper hand with 28 jokers takes about 20 ms (three in Worst and best mode), and only when
  something changes. A paper hand longer than 0.25 s is stopped.

## License

MIT
