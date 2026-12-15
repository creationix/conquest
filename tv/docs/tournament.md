# Computer lord tournament

The [standings](tournament.csv) cover 45,648 simulated games. This is an offline comparison using the opening and rules from commit 8612f82. No weights were fitted on tournament results.

## Choosing an opponent

Try **refined Expert Builder** as the general-purpose opponent. In Domination it placed second in the final and offered the most trades among finalists. Builder has no effect on city races, where refined Expert led both rounds. For the highest observed Domination score, choose full Expert Builder. Neither final produced a decisive margin over second place.

| Final | Entry | Score | Capped | Trade offers per 100 active lord-years |
| --- | --- | ---: | ---: | ---: |
| Domination | Full Expert Builder | 51.74% | 26.6% | 16.15 |
| Domination | Refined Expert Builder | 51.10% | 25.0% | 16.88 |
| Domination | Full Strategic Builder | 51.09% | 26.5% | 16.13 |
| Cities | Refined Expert | 52.06% | 0% | 17.99 |
| Cities | Current Expert | 51.22% | 0% | 19.08 |
| Cities | Refined Strategic | 51.20% | 0% | 17.77 |

Each Domination finalist played 3,456 games. Full Expert Builder scored 50.43% directly against refined Expert Builder in 576 games. Full Expert Rival made the most attacks per active lord-year and full Expert Balanced recovered most often from a large territory deficit (84 of 1,882 qualifying seats). The median completed game lasted 20–21 years.

Each city finalist played 3,840 games. Refined Expert scored 51.56% directly against current Expert across 768 games. Median duration was six years for every finalist. The results cover both duels and multiplayer games and should not be treated as a ranking solely for two-player play.

## Format

Each pairing plays twice on the same map, exchanging seats. A match with more than two seats still has two policies. Each lord plays independently, including against others using the same policy. One side has an extra seat for odd player counts, then the other side does. The winning policy receives one point. At year 80 or 20,000 actions, each side receives half a point. A score of 50% is even against that field.

Each block of 24 scenarios covers every combination of levels 1–4 and 2–7 players. The generator varies maps, starting land allocation, resources, chance and city targets. Each pairing gets its own seeds. The finalists face new maps and stronger competition, so compare scores within a round.

- Domination tested all 27 combinations of three skills, three personalities and three policies. The seven finalists included all six trained Expert combinations and the highest scoring Strategic qualifier.
- City races tested nine combinations. Personality only affects Domination. All six Strategic and Expert entries advanced.
- Current uses the pre-tournament AI from 8612f82. Full adds [learned board scoring](board-value.md) across phases. Refined uses the same logic except in high chance, where it applies learned rankings only to conquest through year eight.

The CSV reports actions per 100 active lord-years. An active lord-year includes at least one decision in a numbered year. Offers count proposals and accepted trades count positive replies by the responding side. Comebacks count individual winners who held at most half the leader's territory, with at least one land, at the first decision from year four onward. Completed game lengths exclude capped games. These measures describe CPU behavior, and human enjoyment still needs playtesting.

## Reproduce on ryze

Use an isolated checkout with dependencies installed. From `tv/` run the following commands. Worker counts can change without affecting the schedule.

```sh
dart build cli -t tool/tournament.dart -o build/tournament
run=build/tournament/bundle/bin/tournament
"$run" dom 24 12 tour-dom > tdom.jsonl
"$run" cities 72 12 tour-city > tcity.jsonl
"$run" dom 288 16 dom-final strategic-full-builder expert-full-balanced expert-full-builder expert-full-rival expert-refined-balanced expert-refined-builder expert-refined-rival > domfinal.jsonl
"$run" cities 384 8 city-final strategic-current-balanced strategic-full-balanced strategic-refined-balanced expert-current-balanced expert-full-balanced expert-refined-balanced > cityfinal.jsonl
"$run" standings tdom.jsonl tcity.jsonl domfinal.jsonl cityfinal.jsonl > tournament.csv
```
