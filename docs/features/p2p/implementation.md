# P2P-мультиплеер: реализация

**Обновлён:** 2026-12-09 · [Дизайн](design.md) · [Тесты](testing.md)

## Подход

Слои снизу вверх, каждый без Defold API, кроме последнего:

1. `game/command.lua` — команда на шаг и её 4-байтная форма.
2. `game/net/bytes.lua` — запись и чтение чисел в строку байт. Без
   `string.pack` и библиотеки `bit`: одинаково в Lua 5.1 (HTML5) и LuaJIT.
3. `game/net/proto.lua` — сообщения `hello`, `welcome`, `match`, `input`,
   `snap`, `event`. `decode` не бросает ошибок: битый пакет даёт `nil`.
4. `game/net/loopback.lua` — транспорт в памяти с задержкой, разбросом и
   потерями на seeded RNG. Задаёт интерфейс транспорта: `send(to, data,
   reliable)`, `recv()`, `id`.
   `game/net/netlib.lua` — тот же интерфейс поверх Poki Netlib. JS-мост
   `bundle_res/web/net/rrnet.js` держит `netlib.Network`, складывает события
   в очередь, Lua забирает её раз в кадр (`html5.run("RRNet.poll()")`, JSON).
   Байты в обе стороны — base64 (`game/net/base64.lua`). Скрипты
   подгружаются только по запросу (`Netlib.load()`).
5. `game/net/session.lua` — сессии хоста и клиента: места, избыточный ввод,
   объединение нажатий, буфер снимков и интерполяция.
6. `game/ragdoll.lua` — `apply_command`, `capture`, `apply_snapshot`.
7. `main/game.script` — места бойцов, сбор команд, тестовый режим петли.

## Карта кода

| Файл | Роль |
|---|---|
| `game/command.lua` | команда, `pack` / `unpack`, `quantize`, флаги нажатий |
| `game/net/bytes.lua` | `writer` / `reader`: u8, i8, u16, i16, u32, fixed, str |
| `game/net/proto.lua` | кодеки сообщений, перечисления фаз, состояний, событий |
| `game/net/loopback.lua` | транспорт-петля для тестов и `rr.net=loop` |
| `game/net/netlib.lua` | транспорт Poki Netlib: `load`, `new(game_id)`, `create`, `join`, `quick`, `update` |
| `game/net/base64.lua` | base64 для моста |
| `bundle_res/web/net/netlib-0.0.21.js` | `@poki/netlib` 0.0.21, сборка `legacy` (глобальный `netlib`), ISC |
| `bundle_res/web/net/rrnet.js` | мост: `RRNet.init/create/join/quick/send/poll/close/info` |
| `tools/net_smoke.js` | хост и клиент в двух окнах headless-браузера |
| `game/net/session.lua` | `host(ep, {seats})`, `client(ep, host_id, name)` |
| `game/ragdoll.lua` | `apply_command`, `face_yaw`, `capture`, `apply_snapshot` |
| `game/bot.lua` | `update(b, dt, ctx, cmd)` заполняет команду |
| `main/game.script` | `seats`, `pad_command`, `gather_commands`, `net_loop_step`, `net_loop_snapshot` |
| `tests/test_net.lua` | 12 тестов слоёв 1–5 |

## Поток одного шага

```
on_input: нажатие → latch[pad] |= флаг           (только в фазе fight)
fixed_update:
  [rr.net=loop] клиент: poll, pad_command(1) → send_input; петля: tick; хост: poll
  gather_commands: для каждого места → команда → ragdoll.apply_command
  ragdoll.step × 4
  [rr.net=loop] хост: раз в 3 шага capture → snapshot; замер ошибки
  handle_events: звук и эффекты; [loop] host:event
```

## Тестовый режим `rr.net=loop`

`--config=rr.net=loop` (в смоуке `-Cfg "rr.net=loop"`) ставит игрока 1 на
место `remote`. Его клавиатура кормит клиентскую сессию, пакеты идут через
петлю с задержкой `rr.net_lag` (3 шага), разбросом 1 и потерями
`rr.net_loss` (0,1). Хост отдаёт команду месту 1. Раз в 120 шагов в консоль
пишется строка: такт, место, пакеты и потери, КБ/с, последний снимок,
события, максимальная ошибка позиции после кодирования.

## Что осталось для игры по сети

1. ~~Транспорт~~ — сделан на Poki Netlib.
2. Экран лобби в меню: создать комнату с кодом, ввести код, быстрый поиск,
   список игроков, старт у хоста.
3. Режим клиента в `game.script`: не вызывать `ragdoll.step` и ботов,
   каждый кадр брать `client:sample(t)` и ставить тела `apply_snapshot`.
4. Директор отдаёт баннеры и состав бойцов через `match` и `event`, HUD
   клиента читает их вместо локального `game.state`.
5. Места `remote` из `host:take_joined()` вместо тестовой петли.

## Почему не расширение defold-poki-netlib

Готовая обёртка `indiesoftby/defold-poki-netlib` — нативное расширение
(C++), его сборка идёт через облачный сервер Defold. Кроме того, в её
`lib_netlib.js` (коммит c6de68c, 2024-09-18) `send` и `broadcast` берут
`HEAPU8.slice(cData, cDataLen)` вместо `slice(cData, cData + cDataLen)`,
то есть отправляют пустые данные. Свой мост на `html5.run` проще и не
меняет сборку.

## Тестовый онлайн-режим

`?net=host` — загрузить Netlib, создать лобби на 2 игроков, начать versus,
место 2 удалённое. `?net=join&code=XXXX` — войти, после соединения с
лидером лобби (хостом) отправить hello и слать команды игрока 1. Обе стороны
публикуют `window.__rrnet` (роль, лобби, место, такт, снимки, позиция
куклы 2), это читает `tools/net_smoke.js`.

## Риски и TODO

- У клиента тела между снимками продолжают симулироваться. Если дрожь будет
  заметна, отключать гравитацию частей у клиента или слать скорости.
- Задержка ввода у клиента = пинг + буфер. Предсказания на клиенте нет.

## История

- 2026-12-09: реализовано: команды, места, протокол, сессии, петля.
