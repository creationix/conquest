# Testing the computer lords

See the [mixed-skill tournament](tournament.md) for the head-to-head rankings across skills, models and personalities.

See [board evaluation and Encantis lookahead](board-value.md) for the post-draft experiment and [training the territory draft model](draft-training.md) for the offline strategy tournament, weight updates and held-out results.

Run large batches on ryze in a private copy under `~/work`. Keep the logs and traces there. From the repository root, use the Flutter SDK on PATH and hydrate the package once with `cd tv && flutter pub get`. Run the following commands from `tv/`.

```sh
# Exercise the current policy in every seat.
dart run tool/campaigns.dart --cases=2304 --jobs=12 > ../self.jsonl

# Compare two skills with swapped seats. Choose casual, strategic or expert.
dart run tool/campaigns.dart --skill=expert --against=strategic --cases=4608 --seed=skillholdout --jobs=12 > ../skills.jsonl
dart run tool/campaigns.dart --skill=expert --against=strategic --domination=true --cases=576 --seed=skillholdout --jobs=12 > ../dom.jsonl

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

## Deeper search

The [Encantis core](../../encantis/README.md) projects one capture and tests adjacent follow-ups. Whole-turn search remains future work.


## Per-player skill comparison

The `skillholdout` series used 4,608 swapped pairs per matchup for city victories. Estimates below give half credit for capped games. Approximate 95% intervals use the standard error of the pair means. In multiplayer the score counts a win by any seat running the first skill, with each lord playing independently.

| Matchup | Wins | Losses | Capped | Score |
| --- | ---: | ---: | ---: | ---: |
| Strategic vs Casual | 6,081 | 3,132 | 3 | 66.0% ± 0.8 pp |
| Expert vs Strategic | 4,861 | 4,352 | 3 | 52.8% ± 0.8 pp |
| Expert vs Casual | 6,232 | 2,983 | 1 | 67.6% ± 0.8 pp |

Expert scored 54.0%, 51.4%, 52.7% and 53.0% against Strategic at rules levels 1 through 4. In two-player games it scored 53.5%. These subgroup estimates use fewer games.

Domination used the first 576 pairs per matchup with the city target disabled. Of 3,456 games, 2,222 reached a cap. Expert scored 50.8% ± 1.4 percentage points against Strategic, with 214 wins, 195 losses and 743 caps. Strategic scored 60.9% against Casual and Expert scored 61.4% against Casual. The data leave Expert’s edge over Strategic in Domination uncertain.

On ryze, running the native AOT `perf_bench` executable for 120 games per skill (second argument 1, 2 or 3), first-attack decisions took 12, 18 and 26 microseconds on average. The 95th percentiles were 16, 33 and 54 microseconds. Device performance may differ.

## Domination catapults

Run `dart run tool/campaigns.dart --seed=skillholdout --cases=576 --jobs=10 --domination=true --skill=expert --against=strategic` from `tv`. Each seed is played in both seat orders. The cap is 80 years or 20,000 steps. The baseline is build 6 (`f0ac603`). Both catapult variants cost 10 goods to build and 3 per shot, with a range of 14 map squares. Neither transfers land.

| Rules | Games capped out of 1,152 | Median years for completed games |
| --- | ---: | ---: |
| Build 6 | 743 | 17 |
| One attack spent per shot, up to two shots | 290 | 24 |
| One shot per turn, independent of attacks | 300 | 24 |

The independent shot keeps both attacks available for a follow-up. The ten-game difference between variants also reflects the change in shot limit. The medians exclude unfinished games, so they describe different sets of matches.

### Catapults placed on land

The same 576 paired seeds compare six prices for a catapult that fires from its own land and moves one step or travels by boat. Each lord still gets one independent shot per turn. Completed games had a median of 23 years at every price.

| Build cost | Shot cost | Games capped out of 1,152 |
| ---: | ---: | ---: |
| 10 | 3 | 283 |
| 8 | 3 | 272 |
| 7 | 3 | 275 |
| 6 | 3 | 282 |
| 8 | 2 | 316 |
| 6 | 2 | 337 |

Use 8 goods to build and 3 to fire. Only three games separate 7 and 8, so there is little evidence to favor one over the other. The higher price keeps placement a bigger investment. Cheaper shots increased the number of unfinished games at both build prices tested.

### Choosing a piece and trading

With enemy catapults now vulnerable and the AI choosing a piece, 284 of the same 1,152 games reached the cap. Across 50,414 shots the median distance rounded to 7 squares. A rear land has no neighbor of a different owner, including unclaimed neighbors. Of the shots, 11,063 started in the rear, 13,075 ended in the rear and 4,938 did both.

For the economy experiment, restrict the same run to 720 games starting with at least three lords and level 2 or higher. Fixed builds use equal quantities of timber, iron and gold. The experimental rules changed affordability and payment, leaving AI spending reserves and trade valuations unchanged. In the pass runs every AI marked itself ready without proposing a deal.

| Build | Fire | Deals accepted | Games with a shot | Games capped |
| --- | --- | ---: | ---: | ---: |
| 8 flexible | 3 flexible | 18,467 | 694 | 221 |
| 1 each | 1 coal | 21,778 | 707 | 259 |
| 2 each | 1 coal | 19,511 | 651 | 253 |
| 2 each | 2 coal | 19,663 | 631 | 241 |
| 8 flexible, pass | 3 flexible | 0 | 681 | 175 |
| 1 each, pass | 1 coal | 0 | 611 | 200 |

Trading improved access to shots more under the one-of-each recipe. More games also reached the cap. Longer games provide more trading opportunities, and these recipes change the total cost as well as the mix of goods. Keep flexible payment for now.

## Domination personalities

Set Victory to Domination to choose a style on each computer seat. The skill selector still controls search depth. Old and unrecognized styles use Balanced. Styles stay in the lobby when switching victory conditions and have no effect during a city race.

The design follows the idea of expressing preferences through a few explicit priorities from [Holmgård’s procedural personas research](https://en.itu.dk/-/media/EN/Research/PhD-Programme/PhD-defences/2015/Holmgard2015_Procedural_Personas_for_Player_Decision_Modeling_and_Procedural_Content_Generation-1-pdf.pdf). Each style uses the same Encantis search and game rules. The timing and preferences below come from Conquest experiments.

- **Balanced** starts saving in year 10 and holds back goods for shots from year 14.
- **Builder** starts saving in year 14 and keeps spending available goods on development after building a catapult.
- **Rival** starts saving in year 8, reserves goods from year 12 and takes its independent action early, favoring enemy catapults.

All three can build earlier with four goods left over and use the independent action even after the regular moves run out. In the initial Strategic screening, saving from year two scored 34.9% against the year-six policy. Delaying until year ten with the surplus exception scored 57.2%. Changing only the end-of-turn decision scored 53.0% against the previous AI.

### Reproducing the tournament

From tv/ on ryze, use the native CLI to compare equal skills on the same maps. Each game records the styles and a separate count of shots by policy and piece. Omit --against for single-policy play. The comparison script can also take a previous ai.dart snapshot in place of --against.

```sh
dart build cli -t tool/campaigns.dart -o build/arena
for skill in casual strategic expert; do
  for pair in 'builder balanced' 'rival balanced' 'rival builder'; do
    set -- $pair
    build/arena/bundle/bin/campaigns --domination=true --seed=lordsfinal --cases=576 --jobs=12 \
      --skill="$skill" --against="$skill" --style="$1" --opponent-style="$2" > "../$skill-$1-$2.jsonl"
  done
done
git show e9a74d1:tv/lib/engine/ai.dart > ../before.dart
sh tool/compare.sh --domination=true --seed=lordscheck --cases=1152 --jobs=12 < ../before.dart > ../check.jsonl
```

### Held-out results

The tournament covered all four rule levels, two to seven lords, varied resources, chance, selection, water and world settings. Each matchup used 576 scenarios played twice at each skill for 3,456 games. Scores give the first style half credit for capped games. Approximate 95% intervals use the standard error across scenarios after averaging both seat assignments and all three skills within each scenario.

| Matchup | Casual | Strategic | Expert | Overall | Wins | Losses | Capped |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Builder vs Balanced | 53.3% | 52.0% | 52.5% | 52.6% ± 0.7 pp | 1,324 | 1,143 | 989 |
| Rival vs Balanced | 48.0% | 49.3% | 49.6% | 49.0% ± 0.9 pp | 1,240 | 1,310 | 906 |
| Rival vs Builder | 44.8% | 47.8% | 48.2% | 46.9% ± 0.9 pp | 1,099 | 1,312 | 1,045 |

Rival spent 63.5% of its shots on enemy catapults, compared with 27.2% for Balanced and 28.0% for Builder. Builder scored highest while Balanced had fewer capped games in its matchups. Across the tournament 2,940 of 10,368 games reached year 80, including 2,055 with two lords left. Extending the Strategic Rival vs Builder replay to 160 years reduced caps from 341 to 265. A capped game need not be a permanent stalemate.

Against the previous AI at e9a74d1, Strategic Balanced scored 61.7% ± 1.4 percentage points in 1,152 separate swapped pairs (1,184 wins, 646 losses, 474 caps). On the same 1,152 maps in single-policy play, the previous AI capped 257 games and Balanced capped 255. Completed games had median lengths of 22 and 21 years respectively. The stronger default still leaves a substantial long-game problem.

## Boat planning

Use `--naval=true` to run the level 3 and 4 half of the scenario grid. Each 12-case block covers both levels and two through seven players. The index passed to `--start` counts selected cases. The JSON case and seed retain the original full-grid number, so a case can be replayed without the filter using its original number. The `boats` field counts purchases by currency, shipments and resolved sea attacks by policy. File-based comparisons now give the reference the same skill as the candidate.

From tv/ on ryze, compare against the previous policy using the same rules and conquest planner. The new Encantis fleet operation runs only for the new policy.

```sh
git show 039b0f2:tv/lib/engine/ai.dart > ../prior.dart
for skill in casual strategic expert; do
  sh tool/compare.sh --skill="$skill" --seed=regatta --jobs=12 --naval=true --cases=1152 --domination=true < ../prior.dart > "../dom-$skill.jsonl"
  sh tool/compare.sh --skill="$skill" --seed=regatta --jobs=12 --naval=true --cases=576 < ../prior.dart > "../race-$skill.jsonl"
done
```

Buying only for immediate gains sacrificed useful coastal defense. Spending gold early also hurt in high-chance games. The chosen policy compares the best new route on each sea with existing boats. It prioritizes timber, requires a larger gain to spend gold, and leaves early purchases to other investments on high chance or one city from victory. Spare timber can still strengthen a port. Level 4 can ferry cargo to a friendly shore or move an idle boat to a better departure point.

| Held-out comparison | Casual | Strategic | Expert | Overall | Wins | Losses | Capped |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Domination | 54.3% | 55.4% | 56.0% | 55.2% ± 0.8 pp | 3,057 | 2,333 | 1,522 |
| City race | 51.0% | 51.6% | 49.5% | 50.7% ± 1.0 pp | 1,752 | 1,704 | 0 |

Balanced personalities played both seats of each comparison in turn. The approximate 95% intervals use the standard error across scenarios after averaging both legs and all three skills within a scenario. Caps count half. In Domination, scores by chance were 55.9% low, 59.1% medium and 50.7% high. New lords won 50,811 of 64,782 sea attacks and previous lords won 31,926 of 46,035. Opportunity counts depend on how long each lord survives.

Separate Strategic self-play on the same 1,152 Domination scenarios had 206 caps with the new policy versus 270 with the old one. Completed games took a median of 21 versus 22 years. The limit was 80 years or 20,000 steps.

A native AOT timing sample on ryze used 120 level 4 Expert Domination games per policy. The 95th percentile for choosing a Development action went from 12 to 24 microseconds and Shipment from 30 to 49 microseconds. These are server measurements.
