# Testing the computer lords

Run large batches on ryze in a private copy under `~/work`. Keep the logs and traces there. From the repository root, use the Flutter SDK on PATH and hydrate the package once with `cd tv && flutter pub get`. Run the following commands from `tv/`.

```sh
# Exercise the current policy in every seat.
dart tool/campaigns.dart --cases=2304 --jobs=12 > ../self.jsonl

# In a Git checkout, export a trusted, compatible policy before comparing.
git show bedc0c3:tv/lib/engine/ai.dart > ../reference.dart
sh tool/compare.sh --cases=4608 --seed=holdout --jobs=12 < ../reference.dart > ../matches.jsonl

# Replay one pair and record the inputs and decisions.
sh tool/compare.sh --seed=holdout --start=606 --cases=1 --trace=../trace.jsonl < ../reference.dart
```

For a copy without Git metadata, export the reference from the local checkout and transfer it alongside the sources. The comparison script executes the supplied Dart code against the current rules. Use a pinned revision for comparisons across experiments.

## Design

- The default is 24 cases starting at index 0, seed prefix `training`, one worker. Each block of 24 covers all four rules levels crossed with two through seven players. Within each combination, independent shuffled cycles vary chance, resources, pick or deal, three to six cities, generated map size and water. Classic maps enter at levels 3 and 4. Use multiples of 288 for full cycles. Water is ignored on classic maps. This samples combinations, it does not enumerate the full product.
- Self-play runs once per case. Comparisons shuffle seats, assign half (rounded down) to the candidate, then swap all seats on the same map and seed. Each lord plays independently. Each policy plays each seat once per pair, including with odd player counts. Decisions can diverge and consume different random draws.
- Output is one JSON object per game, ordered by case then leg regardless of worker count. Standard error shows results by setting. A win scores one, a loss zero, and a cap half. Games stop after `--years=80` or 20,000 actions. Inspect caps separately. A wrong actor, invalid move, stalled state or failure to advance the version fails the run. The app's fallback moves are disabled.
- Use `--start` with the numeric suffix of a failing seed and keep the same seed prefix. Traces require one case. They contain the state before each committed move, the chosen action and the candidate flag, in game order. Both legs are included for comparisons. Keep traces small by selecting individual cases.

## First comparison

The baseline at `bedc0c3` includes the stale trade fix. Both policies therefore face the same legality checks. The candidate estimates the best adjacent follow-up after a capture, weighs unsupported odds and cargo risk, and values only additional production from a new city.

In 4,608 held-out pairs the candidate won 6,082 games, the reference won 3,133 and one reached the year cap. The candidate scored 66.0% overall. Levels 1 through 4 scored 68.9%, 65.6%, 66.0% and 63.5%. Low, medium and high chance scored 56.6%, 57.9% and 83.6%. The capped case was 606, a two-player low-chance stalemate. In 2,304 training self-play cases the new policy finished every game and the baseline capped six. Both had a median of six years for completed games.

These results measure relative strength against that reference. They do not measure enjoyment or strength against humans. Use a new seed prefix for independent evaluation after tuning. Treat a pair as one sample when estimating uncertainty.

## Second comparison

Use the first improved policy as the reference. From `tv/`, run these on ryze with the reference exported as above.

```sh
git show cc9eb15:tv/lib/engine/ai.dart > ../first.dart
sh tool/compare.sh --seed=winter --cases=4608 --jobs=12 < ../first.dart > ../winter.jsonl
sh tool/compare.sh --trades=1152 < ../first.dart
```

The new policy projects successful captures on a private board using the same occupation logic as the rules. It tests legal routes to neighboring targets and discounts exposed gains. It also considers two affordable city placements in low chance, forecasts computer alliance choices in threshold contests, and drafts differently in duels. No new victory condition or random roll was added.

| Opponent | Suite | Wins | Losses | Capped | Score |
|---|---|---:|---:|---:|---:|
| First improvement, cc9eb15 | winter | 5,179 | 4,034 | 3 | 56.2% |
| First improvement, cc9eb15 | holdout | 5,271 | 3,944 | 1 | 57.2% |
| Original baseline, bedc0c3 | holdout | 6,652 | 2,563 | 1 | 72.2% |
| Same new policy with old follow-up estimate and no adjacent unit transfer option | winter | 4,890 | 4,321 | 5 | 53.1% |

The fresh winter comparison scored 55.8%, 56.1%, 56.6% and 56.3% by level. Scores for two through seven players were 52.4%, 54.6%, 55.1%, 56.8%, 58.7% and 59.7%. In 2,304 training self-play games, one capped and the median completed game lasted six years.

The original holdout-606 tie reached 17 cities on both sides in year six. Neither player could take a border in low chance. Replaying with the new policy against the original baseline finishes in year three in both seat orders, one win each. Other caps still occur. Winter-2039 had 12 cities each. In winter-1570 and winter-2359, the player with abundant gold had too little land to reach the target and the opponent lacked gold. Capped rows now include surviving players, land, cities and inventory. Game action counts distinguish accepted and declined trades.

### Human trade opportunities

The trade audit uses the candidate's self-play positions with the `market` seed prefix. At the start of each eligible trade phase it rotates one seat into the human role on a copy, skipping eliminated seats. It asks each policy independently for its first offer to that seat in actor order, then tests what accepting would make newly affordable and placeable. Nothing is committed to the source campaign. A case counts once even if multiple builds become possible.

Across 3,312 sampled positions, the first policy proposed 704 offers, 235 unlocking a build and 129 unlocking a city. The new policy proposed 1,665 offers, 837 unlocking a build and 549 unlocking a city. This measures opportunities. It cannot predict human acceptance or enjoyment.

## Future Encantis work

Keep the rules authoritative in Dart. Start with a pure decision function equivalent to `chooseAction(GameState, int) → Action?`. A null result means wait for another actor. Avoid mutating the input or looking ahead at the RNG stream. Use traces to compare committed decisions with the Dart policy, then run the port in the harness to exercise waits and validate actions. Measure decision cost including data transfer before adding deeper search. The current follow-up estimate examines neighboring territories only and does not simulate whole turns.
