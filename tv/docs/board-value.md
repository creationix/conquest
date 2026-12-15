# Teaching the AI to evaluate a board

This experiment runs in the [campaign harness](campaigns.md). Both sides use the current opening, including the same land selection logic. The [draft experiment](draft-training.md) stays off. The playable Expert now uses the refined policy below. Strategic uses the former Expert tactics and Casual is unchanged. New computer seats start with Builder in Domination. Saved lobbies and games retain their existing skill and personality settings.

Here and in the lab CLI, “current” refers to the original tournament baseline. Training and reproduction use classicAction. The ordinary campaign harness uses the playable lineup.

## How the model learns

We ran 5,760 Balanced Strategic games per victory condition with the current AI. Once a year through year eight and every fifth year thereafter, the recorder looks for one rotating phase (conquest, development, shipment or trade). It records the board before the first decision in that phase if it occurs. Each surviving lord gets the same 16 measurements, regardless of its seat or the size of the map.

- Holdings include land, cities, equipment, horses, boats and catapults.
- Production includes four resource yields with nearby city bonuses, pastures and stock capped at 12.
- Geography includes friendly links counted from each end, exposed lands and cities, and strongly defended borders.

The eventual winner supplies the label. We excluded 1,043 unfinished Domination and two unfinished city games. The remaining data supplied 44,356 and 26,882 positions, respectively. Each sampled game has total weight one, so a long game cannot outweigh a short one.

Each model starts with 16 zero weights. Multiplying each measurement by its weight and adding gives a score. Softmax turns the scores of the remaining lords into shares adding to one. If the winner had more iron income than the model's predicted average, that example nudges the iron weight up. We combine all examples in each of 150 updates using Adam with a small penalty on large weights (L2 coefficient 0.01). The two victory conditions learn independently.

On 1,152 additional games per mode, the table compares picking the highest scoring lord with picking by cities plus 0.1 per land. Accuracy and log loss use the same game weighting. Lower loss is better. We omitted 235 and two unfinished games respectively, so predictions may be less reliable in stalled positions.

| Objective | Boards | Simple accuracy | Learned accuracy | Simple loss | Learned loss |
| --- | ---: | ---: | ---: | ---: | ---: |
| Domination | 8,603 | 67.9% | 74.9% | 0.787 | 0.599 |
| Cities | 5,368 | 56.4% | 65.1% | 1.030 | 0.876 |

## How it plays

Encantis scores a projected position by subtracting the strongest rival's score from our score. This avoids computing probabilities for every lord during search. The planner considers a successful capture, a likely adjacent second capture at a 55% discount factor when another action remains, and lost cargo on failure. It weights changes by the chance of each outcome. The second capture changes ownership only. It never looks at the random number stream. The estimate stands in for the rest of the game beyond this short search.

An early version let the model veto attacks and scored just 43.5% in a 576-game Domination trial. Taking land can make a border look vulnerable even when advancing is worthwhile. The current version keeps the usual tactical eligibility checks and uses learned values to rank eligible moves. It also compares same-cost building locations, spare shipment opportunities, already planned catapult shots and purchases unlocked by CPU trades. The existing AI still chooses what to buy and handles diplomacy with humans.

## Head-to-head results

Each scenario runs twice, exchanging which seats use the experimental AI. All seats are Balanced with the same skill. The winner's policy gets one point, the loser zero and each side gets half a point at the year 80 limit. The 1,152 Domination and 576 city scenarios cover levels 1–4, 2–7 lords, both selection methods, varied maps, chance and abundance. The city targets range from three to six. Each skill repeats the same scenarios. The final seeds are separate from fitting, prediction checks and tuning.

| Objective | Skill | New wins | Current wins | Capped | New score |
| --- | --- | ---: | ---: | ---: | ---: |
| Domination | Casual | 1,208 | 610 | 486 | 63.0% |
| Domination | Strategic | 1,060 | 745 | 499 | 56.8% |
| Domination | Expert | 1,073 | 756 | 475 | 56.9% |
| Cities | Casual | 673 | 478 | 1 | 58.5% |
| Cities | Strategic | 607 | 545 | 0 | 52.7% |
| Cities | Expert | 587 | 565 | 0 | 51.0% |

Averaging the six scores per scenario before estimating uncertainty gives approximate 95% intervals of 57.9–59.9% for Domination and 52.5–55.6% for cities. Expert city races alone are inconclusive. Domination scores by rules level were 59.2%, 56.3%, 59.9% and 60.2%.

In another 2,304 Strategic Domination games, the full policy scored 52.7% (±1.3 percentage points) directly against the same model without second-capture or failure scoring. Conquest scoring alone with both projections scored 55.2% against the current player in a separate 2,304 games.

On ryze, 25,609 Expert conquest decisions on identical level-four Domination positions took 89 µs at the 95th percentile for the current AI, 199 µs for the shorter model and 259 µs for the full version. These native Linux timings include routine phase decisions. They do not measure TV or browser frame times.

## Long games

In Strategic Domination self-play on the final scenarios, 252 games hit the limit with the full model versus 218 with the current policy. The increase was concentrated in high chance (129 versus 77 of 384). Removing failure scoring alone gave 114 high-chance caps, removing the trade filter gave 120 and limiting the model to conquest gave 93.

We tested a narrower policy on fresh scenarios (`value-check`). For high chance it uses the model only to rank conquests through year eight and returns to normal play afterward. It retains the full model in low and medium chance. The change brought the cap rate back near the current AI's in Strategic self-play.

| All seats use | Reached year limit / 1,152 | High chance only / 384 |
| --- | ---: | ---: |
| Current | 226 | 80 |
| Full model | 273 | 135 |
| Narrower policy | 216 | 78 |

Against the current Strategic AI, the narrower policy won 1,085, lost 792 and capped 427 for **56.4%**. High chance alone scored 49.7% (307 wins, 312 losses, 149 capped). The improvement came from low and medium chance. This is the version to try first for Strategic Domination. The cap is a measurement limit. A game reaching it may still be winnable.

## Reproduce on ryze

From a private checkout with dependencies installed, run in `tv/`. The fitted weights are included in `tool/board_weights.json`. Training is optional.

```sh
dart build cli -t tool/board_lab.dart -o build/lab
lab=build/lab/bundle/bin/board_lab
weights=tool/board_weights.json
"$lab" train 5760 16 > ../refit.json
for skill in casual strategic expert; do
  "$lab" "$weights" 32 dsctfra --domination=true --cases=1152 --seed=value-finals --jobs=12 --skill=$skill > ../dom-$skill.jsonl
  "$lab" "$weights" 32 dsctfra --domination=false --cases=576 --seed=value-finals --jobs=12 --skill=$skill > ../race-$skill.jsonl
done
"$lab" "$weights" 32 dsctfra --vs-short --domination=true --cases=1152 --seed=value-finals --jobs=12 > ../short.jsonl
"$lab" "$weights" 32 dsctfrah --domination=true --cases=1152 --seed=value-check --jobs=12 > ../guard.jsonl
"$lab" "$weights" 32 dsctfrah --self --domination=true --cases=1152 --seed=value-check --jobs=12 > ../guardself.jsonl
"$lab" "$weights" 32 dsctfra --self --domination=true --cases=1152 --seed=value-check --jobs=12 > ../fullself.jsonl
"$lab" "$weights" 0 x --self --domination=true --cases=1152 --seed=value-check --jobs=12 > ../control.jsonl
```

The number after the weights path scales the model contribution to conquest ranking. Zero disables that contribution. Use `x` for no additional options or combine these letters.

| Flag | Effect |
| --- | --- |
| d | Compare development locations |
| s | Consider spare shipments |
| c | Reconsider catapult targets |
| t | Filter CPU trades |
| f | Score a second capture |
| r | Include possible cargo loss |
| a | Reduce influence to 10 in high chance |
| h | Restrict high chance to conquest through year eight |

The default opponent is the original tournament baseline. Use `--vs-short` to remove f and r from the opponent only. Use `--self` to play a single campaign per scenario with identical policies in all seats. Other options follow [campaigns](campaigns.md).
