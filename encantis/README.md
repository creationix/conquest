# Conquest computation in Encantis

[core.ents](src/core.ents) provides the following synchronous operations.

- `spread` chooses starting cells for territory growth on each land mass.
- `polish` improves a draft by swapping territories and scoring resource distribution and connected regions.
- `fleet` compares the best available sea routes before and after a purchase or shipment. It also scores spare timber purchases and deliveries to friendly coasts.
- `plan` ranks attack routes, projects a successful capture on a scratch board, checks neighboring follow-ups and discounts exposed gains. It uses no random draws.
- The [Expert board evaluator](../tv/docs/board-value.md) uses `describe` to extract features, `assess` to compare a lord with its strongest rival and `value_plan` to score projected positions. Ordinary `plan` resets the influence to zero on every call, including when sharing a worker with experimental players.

The evaluator reserves scratch words 16000–16127 for site codes plus a catapult bit (8), 16128–16239 for seven rows of 16 features and 16240–16255 for coefficients scaled by 100,000. Words 16256–16258 set influence, follow-up and failure scoring. The output from `assess` is in word 16. All offsets are relative to `buffer()`.

Dart runs the turns, validates moves, manages saves and handles the rest of the computer player's decisions. Each isolate has its own instance. The native build hook links generated C with explicit bounds checks. On web, Flutter starts after the same module loads as WebAssembly.

## Per-player search

Each computer lord has an `aiDepth` independent of the campaign rules. Old saves and new seats default to Strategic. The Node reference tests load the same Wasm planner as the Flutter web app.

| Value | Skill | Search |
| --- | --- | --- |
| 1 | Casual | Judge the immediate capture without predicting alliances. Pass below 45% odds. |
| 2 | Strategic | Predict votes, check follow-ups and estimate rival replies using the former Expert planner. |
| 3 | Expert | Add learned board scoring to Strategic tactics. In high chance, limit scoring to conquest through year eight. |

Both higher skills use tactical depth 3 in the core. The Expert player also calls value_plan with weights for the active victory goal. The tactical planner scores exposure before and after moves. It approximates a second capture by changing ownership alone. It does not simulate entire turns or sample dice. Development also considers city safety and how much a defensive investment changes the odds.

## Building

Ordinary Flutter builds use the committed generated files. After editing Encantis, use the compiler and wasm2c versions in [versions](versions). On ryze in a private checkout, run these commands from the repository root.

```sh
sh encantis/build.sh
cd tv
flutter pub get
flutter test
dart build cli -t tool/perf_bench.dart -o build/perf
build/perf/bundle/bin/perf_bench 120
sh tool/web.sh
```

Set `ENCANTIS` and `WASM2C` if the pinned binaries are outside PATH. Commit the generated files in `encantis/c` and `tv/web/core.wasm` with the source. Use `dart run` for scripts so Dart loads native assets. See [campaign comparisons](../tv/docs/campaigns.md) for testing win rates with swapped seats.

## Shared memory

The host writes into the 16,384-word buffer returned by `buffer()`. The address is in bytes. All indices within the buffer are signed 32-bit word indices. Calls never grow memory. The map sampler uses the buffer independently of the other board operations.

For a board, words 0 and 1 hold territory and player counts, up to 128 and 7. Words 2–8 hold draft order or player status. Word 9 holds RNG state for dealing or the chance setting for planning. Words 10–15 hold the attacker, follow-up flag, leader, level, barren kind and end of adjacency data. Words 16–22 return the target and route. Word 23 holds the acting player’s skill. Words 24–30 are scratch space for standings. Word 31 holds the number of seas.

For `fleet`, word 14 selects shipment (0), building with timber (1), building with gold (2) or spending surplus timber on a defensive port (3). Territory offset 9 indicates a catapult instead of a previously tried land. The result uses word 16 for the friendly destination or −1 for no move and word 22 for the sea. Shipments return the origin in 18 and cargo flags in 20 and 21 for a weapon and horse respectively.

Starting at word 32 each territory uses twelve words in order. They hold owner, resource kind or value in tenths, neighbor offset and count, horse, weapon, city, boat count, stockpile value, already tried flag, sea offset and count. Variable-length lists follow the records. Sea entries hold sea id, free berths and boats on that sea.
