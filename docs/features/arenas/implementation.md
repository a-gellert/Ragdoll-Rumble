# Арены: реализация

**Обновлён:** 2026-12-09 · [Дизайн](design.md) · [Тесты](testing.md)

## Файлы

| Файл | Что делает |
|---|---|
| `tools/gen_level.js` | Описывает арены (`ARENAS`), проверяет их и пишет `main/arenas/<id>.collection`, `main/main.collection` и `game/arena.lua` |
| `main/arenas/*.collection` | **Генерируются.** Пол, бортики, декор, ящики `crate1..N` одной арены |
| `main/main.collection` | **Генерируется.** Куклы, камера, небо, город вокруг, улица; у `game` — `collectionfactory` `arena_<id>` на каждую арену |
| `game/arena.lua` | **Генерируется.** `list`: id, число ящиков, `bounds`, `spawns`, `duel`, `walk` (прямоугольники пола), `nav` (путевые точки); `parts` — раскладка куклы |
| `game/nav.lua` | Чистый Lua без движка: `walkable`, `edge` (ближайший провал, 16 лучей), `clear`, `next_point` (Дейкстра по путевым точкам) |
| `game/bot.lua` | Обход через `Nav.next_point`, взгляд вперёд через `Nav.walkable`, вынос к краю через `Nav.edge` |
| `main/game.script` | `pick_arena`, `load_arena`, `bind_arena` |

## Смена арены

1. `start_round` вызывает `load_arena(pick_arena())`. Тот отпускает все
   захваты (суставы на ящиках старой арены), удаляет объекты старой арены и
   создаёт новую через `collectionfactory.create("#arena_<id>")`.
2. Тела новой арены попадают в мир физики только на следующем кадре. Поэтому
   `fixed_update` ждёт, пока `bind_arena` найдёт все `crate<i>#co`, и
   только потом ставит кукол на точки (`reset_round`). Пока ждёт, логика
   раунда стоит.
3. Биты группы ящиков узнаются с первого ящика и добавляются в маску луча
   «пол под ногами» у всех кукол.
4. Выбор — свой поток Park-Miller, seed от `os.time()` при старте;
   повтор подряд исключён сдвигом индекса. `--config=rr.arena=<id>` закрепляет
   одну арену для смоук-тестов.

## Сеть

Снимок мира несёт номер арены (`proto.VERSION` = 2). Клиент не
интерполирует между снимками разных арен.

## Как добавить арену

1. Добавить объект в `ARENAS` в `tools/gen_level.js`: `spawns`, `duel`,
   `nav`, `build()` из помощников `slab`, `plank`, `parapet`, `stripes`,
   `column`, `block`, `prop`, `lamps`, `crates`.
2. Пол держать в пределах x ±10, z ±8: под это рассчитаны тень солнца и
   ближнее кольцо города.
3. Добавить `arena_<id>` в обе локали `game/i18n.lua`, запустить
   `node tools/gen_level.js` и `tools/test.ps1`.
