# Teaching a Conquest CPU to draft

This experiment changes one decision. When players take turns choosing starting lands, which land should the computer pick? The trained CPU uses the standard Strategic AI for the rest of the game. Automatic deals skip the draft. The app and its saves remain unchanged.

## How the model sees a turn

The map already gives us a graph. Lands are nodes, borders are links and each sea has a list of ports. A model working from this graph can play on maps of different sizes. It needs no screenshots, seed, player names or color IDs.

For every available land we calculate a short list of numbers called **features**. Each has a **weight** that tells us how important it is. Multiply each number by its weight, add up the results, and choose the highest scoring legal land. For example, the original model gives a pasture four points. After training, a pasture contributes about 7.51 points. Two friendly neighbors contribute another 4.50 points before the other features are counted. These points rank choices. They are not probabilities.

The first 18 weights cover resources, friendly and rival neighbors, unclaimed land, connected seas and a few interactions with player count, chance and victory conditions. The larger model adds 16 signals including whether the player already produces the other half of an iron and coal pair, nearby pastures and differences between Domination and city races. Each version uses the same weights across every land and player. A packed 18-weight model takes 72 bytes at 32 bits per weight. The experiment uses Dart doubles and readable JSON.

## What one training update does

1. Start with the hand-written weights in [strategy_lab.dart](../tool/strategy_lab.dart).
2. For one scenario, randomly choose plus or minus for each weight. Create two copies of the model. Add the changes to one and subtract them from the other. For example, if pasture starts at 4 with a change of 1, one CPU gets 5 and the other gets 3. All the weights change together.
3. Play twice on the same map and switch all CPU seats for game two. Each lord acts independently. Give the first model one point for a win and half a point for an unfinished campaign. Subtract one from its two-game total to get a vote between −1 and +1.
4. Multiply each random direction by its vote. A sweep supports the winner’s changes, a split contributes zero, and one win plus an unfinished game contributes half a vote. Repeat with a fresh direction for each map.
5. Add the votes for each weight. Divide the resulting vector by its length, then multiply each component by its feature scale and the step size. Add that to the old weights. Skip the update if all votes cancel.

This is a form of evolutionary optimization. The game provides the feedback through the final outcome. We do not have to label each pick as good or bad. A single winning game gives weak evidence because many things change together. Repeated experiments help separate useful choices from luck.

The **radius** controls how different the two trial CPUs are. The **step** controls how far the stored model moves after a whole batch. Feature scales keep changes to counts smaller than changes to yes/no flags.

| Training stage | Updates | Scenario pairs per update | Games | Radius | Step |
| --- | ---: | ---: | ---: | --- | --- |
| Original 18 weights | 24 | 576 | 27,648 | 1 | 1.5 down to 0.54 |
| Continue with 18 weights | 36 | 384 | 27,648 | 0.65 down to 0.21 | 0.75 down to 0.22 |
| Expand to 34 weights | 36 | 384 | 27,648 | Same | Same |

Both continuations start from the same update 24. Extra weights start at zero. Each final model has 60 updates in its history. The two branches share the first 24, so the experiment performed 96 updates and simulated 82,944 training games in total. Each generation uses a new seed family. The two branches use matching scenarios. Each block covers levels 1–4 and 2–7 players. Goals alternate between blocks.

## Six-way tournament

All 15 pairings used 288 scenarios, both victory conditions and both seat assignments for 17,280 games. A score gives half credit for games still running after 80 years or 20,000 actions. In a game with multiple lords, a strategy wins if any one of its lords wins. Swapping sides ensures each strategy plays every seat once per pair.

| CPU | What changed | City race | Domination | Overall |
| --- | --- | ---: | ---: | ---: |
| Trained 18, update 24 | Learned draft scores | 61.6% | 64.3% | 63.0% |
| Current | App policy at 3ffb219 | 52.6% | 51.3% | 52.0% |
| Initial | Same features with hand-set weights | 50.8% | 51.4% | 51.1% |
| Harbor | Extra preference for ports and timber | 48.1% | 47.2% | 47.7% |
| Compact | Strong preference for adjacent holdings | 41.9% | 45.6% | 43.8% |
| Saver | App draft, holds gold for cities during development | 44.9% | 40.1% | 42.5% |

The trained CPU scored 58.2% against the current CPU in the tournament. Against the same opponent on 9,216 independent audit games it scored 56.6% ± 1.1 percentage points, with 4,768 wins, 3,559 losses and 889 unfinished. Its score was 54.6% in city races and 58.5% in Domination. It was essentially tied at level 1 (49.9%) and scored 58.5–59.2% at levels 2–4. These are comparisons against other CPUs.

## Which choices helped?

We reset one group of weights at a time and played the trained CPU against the version with those weights reset. Across 2,304 games per group, the full model scored 53.5% against the resource reset, 51.5% against the nearby resource reset, 51.3% against the border reset and 50.3% against the port reset.

A separate test used 4,608 games per individual reset. Keeping the trained preference for iron and coal scored 53.4%, keeping the pasture preference scored 53.8%, and keeping the bonus for a missing resource scored 49.9%. The evidence favors taking productive sites early. It provides little support for prioritizing the first port regardless of its neighbors, or always choosing a resource simply because it is missing. These effects depend on the other weights and cannot be added together.

## More training and richer inputs

Both branches ran on the same new scenarios. We saved models every six updates. On the development set each entry below compares a checkpoint against the original 18-weight model at update 24. Each comparison used 1,152 games.

| Inputs | Update 36 | Update 48 | Update 60 |
| --- | ---: | ---: | ---: |
| Original 18 | 50.7% | 50.7% | 50.1% |
| Expanded 34 | 51.0% | 48.9% | 51.8% |

Training scores can bounce around because each batch contains different maps and opponents. A later checkpoint can lose to an earlier one. We used a fresh set of 1,728 scenarios to check the result. Both goals and both seat assignments give 6,912 games per comparison.

| First CPU | Opponent | Score of first CPU |
| --- | --- | ---: |
| 18 weights at update 24 | App AI | 57.1% ± 1.3 pp |
| 34 weights at update 60 | App AI | 59.8% ± 1.2 pp |
| 18 weights at update 60 | 18 weights at update 24 | 49.1% ± 1.1 pp |
| 34 weights at update 36 | 18 weights at update 24 | 50.5% ± 1.1 pp |
| 34 weights at update 60 | 18 weights at update 24 | 52.6% ± 1.1 pp |
| 34 weights at update 60 | 18 weights at update 60 | 52.6% ± 1.1 pp |

The richer model’s improvement against the app AI was 2.7 ± 1.5 percentage points on matching scenarios. The difference was larger in city races (55.0% to 59.1%) than Domination (59.2% to 60.5%). This experiment supports a benefit from the additional features together. It cannot tell us which single new input was responsible.

All intervals here are approximate 95% intervals. Average the scores within each scenario before computing 1.96 times the standard error across scenarios. For differences, use the within-scenario differences first. The intervals describe map variation for these particular trained weights. Repeating training with different random directions could produce different models.

## Looking ahead without enumerating every future

Imagine a draft with 30 available lands and five players. Evaluating all sequences through our next choice would mean 30 × 29 × 28 × 27 × 26 × 25, or 427,518,000 possible six-pick sequences. Most will never matter.

The preview CPU first ranks the available lands. For each of its three favorites it plays the pick on a copy of the board. Each intervening rival makes its top predicted pick using the same 34-weight scorer. The preview stops at our next turn or the end of the draft. It never reads future random rolls. In the five-player example it follows just three paths, each with up to four rival replies. It still scores every legal alternative when predicting a reply.

Each path supplies two extra numbers. How attractive is the best pick left for us? How attractive were the picks left to the other players on average? Both are measured in draft points. We first tried this formula.

```text
score = immediate points + 0.65 × next pick − 0.35 × average rival pick
```

For example, ignoring a rival term that is the same for both choices, taking 10 points now and leaving 8 for later scores 15.2. Taking 11 now and leaving 4 scores 13.6. Looking ahead can change the order.

On a new 6,912-game comparison with the 34-weight model, the preview scored 52.0% ± 1.1 percentage points. It scored 53.4% in city races and 50.7% in Domination. In 9,348 identical opening positions, it changed 1,718 choices (18.4%). Native AOT on ryze took a median of 60 microseconds per preview decision versus 4.2 for the 34-weight model alone. The 95th percentiles were 170 and 9.8 microseconds. These timings do not establish TV performance.

The preview assumes each opponent prefers the same lands we do. Humans may surprise it. The draft score also measures relative preference within a position. Its usefulness as a measure of future value has to be tested, especially when comparing different lords. A natural extension is to sample a couple of plausible replies per opponent while keeping a fixed limit on board evaluations.

## Training the two future weights

We froze the 34 existing inputs and added two more, starting at +0.65 and −0.35. Twelve updates of 240 paired scenarios added 5,760 training games. These smaller coefficients used 0.4 times the continuation radius and 0.25 times the step size. The final weights were +0.774 for our next choice and −0.305 for the average predicted rival choice. This branch reached 72 updates. Including the separate 18-weight continuation, there were 88,704 training games and 108 updates across all branches.

On 1,152 new scenarios (4,608 games per comparison), the trained preview scored as follows.

| Opponent | Cities | Domination | Overall | Wins | Losses | Capped |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Same model without preview | 53.2% | 50.6% | 51.9% ± 1.3 pp | 2,172 | 1,997 | 439 |
| Preview with fixed weights | 50.7% | 49.9% | 50.3% ± 1.0 pp | 2,085 | 2,058 | 465 |
| Current app AI | 57.3% | 60.7% | 59.0% ± 1.5 pp | 2,514 | 1,684 | 410 |

The head-to-head comparison supports a small benefit from previewing the next draft turn, mostly in city races. Tuning the two extra coefficients did not establish a further advantage over the fixed formula. For Domination the 34-weight model is the simpler candidate. Comparing raw scores from different seed families can give a misleading ranking. Use the direct match when possible.

## Running the lab

Run on ryze from the private copy of tv/ with Flutter dependencies installed. Each command below is independent after compilation unless it uses a checkpoint generated by another command. Keep CSV files and intermediate snapshots outside the repository. The included JSON files hold the tested weights.

```sh
dart build cli -t tool/strategy_lab.dart -o build/lab
lab=build/lab/bundle/bin/strategy_lab
base=tool/draft_weights.json
small=tool/draft_18_60.json
wide=tool/draft_34_60.json
future=tool/draft_36_72.json

# Train from scratch or continue the saved models.
$lab train 24 576 14 > ../base.json
$lab resume 36 384 11 "$base" 24 ../narrow > ../narrow.json
$lab expand 36 384 14 "$base" 24 ../wide > ../wide.json
$lab forecast 12 240 16 "$wide" 60 ../future > ../future.json

# Run a round robin, compare individual models, and test feature groups.
$lab league "$base" 288 16 draft-cup > ../cup.csv
$lab league "$base" 2304 16 draft-audit current learned > ../audit.csv
$lab ablate "$base" 576 16 draft-effects resources nearby ports borders > ../effects.csv
$lab ablate "$base" 1152 16 draft-resource-check ore pasture missingGood > ../resources.csv
$lab compare "$wide" 1728 16 draft-finals "$small" > ../matched.csv
$lab league "$wide" 1728 16 draft-future learned preview > ../preview.csv
$lab compare "$future" 1152 16 horizon-final "$wide" > ../lookahead.csv
$lab league "$future" 1152 16 horizon-final current preview learned > ../final.csv
$lab bench "$wide"
```

The lab prints summary scores to standard error. Each CSV row records two games, one per seat assignment. The candidate is column a, the reference is column b. In a two-entry league the second name supplied is the candidate. The optional preview uses fixed future coefficients. The learned policy uses whatever weights are present in its input file. To test a new idea, use new seed prefixes for validation and final comparisons. The test results above are already known, so reusing them for tuning would weaken the evidence.
