# Predicting Pick-and-Roll Coverage Before the Screen

[Play Viewer](https://alex-susi.github.io/opendata-basketball/#/play/possession-114243-1-0) · [Model Write-Up](https://alex-susi.github.io/opendata-basketball/#/coverage-model) · [SkillCorner Open Data](https://github.com/SkillCorner/opendata-basketball) · [MIT License](LICENSE.md)


## 01 - Overview

The pick-and-roll is one of the most common plays in basketball. An on-ball screen forces the defense to choose a coverage quickly, and a ballhandler who reads it early can pick his counter sooner. This project tests whether a model of the ten players' movement and positions can predict the coverage before the screen is set.

I built a transformer that takes the last 0.8 s of all ten players' movement and outputs a probability for each of five coverages every 0.04 s. The screen and its four players (ballhandler, screener and their two defenders) are known in advance, so the model predicts how a known screen will be defended.

<br>

## 02 - Key Findings

1. The transformer beats a logistic regression baseline before the screen is set, while the ballhandler can still choose his counter. Log loss is 0.075 lower, 95% CI [0.056, 0.097] from resampling whole games, and lower in all 10 held-out games.

2. The difference is 0.301 after the screen, once the coverage has started, and 0.104 on the main curve, 95% CI [0.092, 0.115].

3. I tested whether movement history improves the predictions. The transformer without history accounts for most of the gain. History adds a small and uncertain 0.004 before the screen, 95% CI [−0.002, 0.011], and 0.007 on the main curve, 95% CI [−0.001, 0.017].

4. Before the screen, the model's top coverage for the screener's defender is right 58.9% of the time, against 51.7% for in-game tendencies.

5. Recall is low for switch (26%) and under + show (22%). A switch looks like over until the defenders exchange players, a median 0.6 to 0.9 s after the pick frame.

<br>

## 03 - Methodology

1. The data are 1,463 screens with all four screen players tracked from −2 s to +1 s. Over + show 34%, over + drop 33%, switch 15%, under + drop 11%, under + show 8%. Ice and blitz (18) are too rare to keep.

2. The inputs are 44 measures per player at 5 moments, 0.2 s apart.
   * Each player's role, position relative to the screener and ballhandler, **level** (distance from the hoop minus the screener's), velocity and acceleration.
   * For the two screen defenders, gap, distance and closing speed to the ballhandler, the screener and the screen spot.
   * The shot or game clock, the defense's in-game tendencies from earlier possessions, and whether each screen player is a guard, wing or big.
   * They exclude player identities, the ball and anything after the prediction moment.

3. The transformer applies self-attention over each player's 5 moments, then over the ten players. The four screen players' outputs give three yes/no probabilities (switch, ball defender under, big showing), whose products are the five coverage probabilities. Predictions average 4 networks of about 46,100 weights, each from a different random initialization.

4. The comparisons are a ridge multinomial logistic regression on the same measures at the current frame only, and the transformer without movement history.

5. Each game is predicted by models trained without it. The site shows −2 s to +1.5 s, and grading covers −2 s to +1 s. **Before screen** weights every frame from −2 s to −0.04 s evenly, and **After screen** every frame from 0 to +1 s. The **main curve**, fixed before tuning, has full weight from −0.9 s (the screen is obvious) to +0.24 s (the ballhandler comes off the screener's shoulder), tapering to 0 at −1.8 s and +0.5 s.

<br>

### [Example Play](https://alex-susi.github.io/opendata-basketball/#/play/possession-188630-1-16)

Jefferson, guarding Marcos, climbs above the level by −0.6 s, so over + drop is the top coverage before the screen (50% at −0.4 s). He slides under around the pick frame, where under + drop, the recorded coverage, reaches 83%.

![Example play](screen_coverage/03_outputs/readme/example_play.png)

<br>

## 04 - Results

Held-out log loss on 1,463 screens, lower is better. The defender columns use the main curve.

| Model | Before screen | Main curve | After screen | Ballhandler's defender | Screener's defender |
| --- | --- | --- | --- | --- | --- |
| **Live transformer** | **1.245** | **1.064** | **0.588** | **0.662** | **0.763** |
| Transformer, no history | 1.249 | 1.071 | 0.588 | 0.666 | 0.769 |
| Logistic baseline | 1.320 | 1.168 | 0.889 | 0.727 | 0.815 |
| In-game tendencies alone | 1.450 | 1.450 | 1.450 | 0.869 | 0.980 |
| League mix of the other games | 1.460 | 1.460 | 1.460 | 0.864 | 1.013 |
| Even split (20% each) | 1.609 | 1.609 | 1.609 | – | – |

Before the screen, the top coverage is right 48.1% of the time, against 46.5% for the baseline and 34.0% for always predicting over + show.

<br>

## 05 - Validation

* In a past-only test, shuffling everything after the prediction moment left all 199 sampled inputs and predictions unchanged.
* From −0.6 s on, probabilities are within about 3 points of observed frequencies. Earlier, the top coverage's probability is 5 to 8 points too high.

<br>

## 06 - Running the Project

Requires R 4.4 and SkillCorner's data in `data/`.

```r
install.packages("renv")
renv::restore(lockfile = "renv.lock")
torch::install_torch()
```

[`screen_coverage/01_scripts/README.md`](screen_coverage/01_scripts/README.md) lists every command in order.

<br>

## 07 - Limitations and Future Work

* The sample is ten games, with about 1,200 training screens per held-out game.
* About 1 in 5 tracked positions are off-camera estimates.

If given more time, I would add a step that predicts the screen and its four players, and link each coverage to the counter and points that followed.

<br>

## 08 - Data and Third-Party Resources

* The data are SkillCorner Open Data, upstream commit `4bbed2e` (2026-09-10, [MIT](LICENSE)), with tracking decompressed to `.jsonl`.
* The model uses the 10 Liga ACB 2025-26 games' tracking, rosters and events, with `picks` giving the coverage labels (`bhrDefType`, `scrDefType`), pick frame and screen players. The season aggregates and `player_id_aliases.csv` set each player's guard, wing or big group in `archetypes/`.
* The code is my own, including the attention layer from my earlier `kickout_transformer/`. R packages are pinned in `renv.lock`.
* The methods follow Vaswani et al. (2017) for attention and Friedman, Hastie and Tibshirani (2010) for glmnet.
