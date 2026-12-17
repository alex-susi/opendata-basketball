# Predicting Pick-and-Roll Coverage Before the Screen

[![Site](https://img.shields.io/badge/Play%20Viewer-Live%20Site-blue)](https://alex-susi.github.io/opendata-basketball/#/coverage-model)
[![R](https://img.shields.io/badge/R-data.table%20%7C%20glmnet%20%7C%20torch-276DC3)](https://www.r-project.org/)
[![Data](https://img.shields.io/badge/Data-SkillCorner%20Open%20Data-orange)](https://github.com/SkillCorner/opendata-basketball)
[![License](https://img.shields.io/badge/License-MIT-lightgrey)](LICENSE.md)


## 01 - Overview

The pick-and-roll is one of the oldest and most common actions in basketball. An on-ball screen forces the defense to react quickly, and the ballhandler must respond quickly to create an advantage. If the ballhandler can read the coverage early, he can pick his counter sooner. This project builds a model that uses the ten players' movement and positions to predict the screen coverage before the screen is set. This project tests whether a model of the ten players' movement and positions predicts the coverage better than that **before** the screen is set.

I built a transformer that takes the last 0.8 s of all ten players' movement and outputs a probability for each of five coverages every 0.04 s, from 2 s before the screen to 1.5 s after. The intended user is a ballhandler, scout, or coaching staff deciding how a screen will be defended, and how early the coverage can be predicted.

The **[Play Viewer](https://alex-susi.github.io/opendata-basketball/#/play/possession-114243-1-0)** shows the live prediction on every screen, with the full write-up on its Screen Coverage Model tab.

> SkillCorner open data, 10 Liga ACB 2025-26 games. Coverage labels are SkillCorner's (`bhrDefType`, `scrDefType`). Live model since 2026-12-05.

<br>

## 02 - Key Findings

1. The transformer beats a one-moment logistic baseline at every stage. Main-curve log loss is 0.104 lower, 95% CI [0.092, 0.115] from resampling whole games, and lower in all 10 games both before and after the screen.

2. Most of that gain comes from the network at a single moment. The 0.8 s of movement history adds 0.007, 95% CI [−0.001, 0.017].

3. The screener's defender is predictable early. Before the screen the model's top coverage for him is right 58.9% of the time, against 51.7% for the defense's in-game tendencies.

4. For the ballhandler's defender, the model is right 68.2% of the time, against 67.0% for "always over".

5. The ball defender's gaps to the ballhandler, the screener and the screen spot are the inputs the baseline depends on most (log loss +0.101 when shuffled at −0.4 s). His **level**, distance from the hoop minus the screener's, ranks fourth.

6. Recall is low for switch (26%) and under + show (22%). A switch is positioned like over until the hand-over, a median 0.6 to 0.9 s after the pick frame. With a guard guarding the screener, switch recall is 48%, against 18% with a big.

<br>

## 03 - Methodology

1. **Screens.** 1,463 graded screens with all four screen players tracked from −2 s to +1 s. Over + show 34%, over + drop 33%, switch 15%, under + drop 11%, under + show 8%. Ice (14) and blitz (4) are too rare to model.

2. **Inputs.** 44 measures per player at each of 5 moments, 0.2 s apart back to 0.8 s ago.
   * Every player's role, position relative to the screener and ballhandler, level, level change, velocity and acceleration. From the pick frame on, level and position are also measured from the screen spot.
   * For the two screen defenders, gap, distance and closing speed to the ballhandler, the screener and the screen spot.
   * Time to act, the defense's in-game tendencies from earlier possessions and ballhandler-to-screener closeness.
   * For the switch output only, whether each screen player is a guard, wing or big.
   * No names, no ball, nothing after the prediction moment.

3. **Transformer.** Attention runs along each player's 5 moments, then across the ten players in 2 layers. The four screen players' rows are the input to three yes/no outputs (a switch, the ball defender going under, the big showing), which multiply into the five coverages. About 46,100 weights, regularized with dropout, weight decay, early stopping and 4 averaged random starts.

4. **Comparisons.** Ridge multinomial logistic regression on the same measures at the current frame only (245 numbers), and the transformer without movement history.

5. **Grading.** Leave one game out. A fixed **main curve** weights each frame, with full weight from −0.9 s (the screen is obvious) to +0.24 s (the ballhandler comes off the screener's shoulder). These are the moments a prediction can still change the ballhandler's decision.

<br>

### Example Play

Jefferson, guarding Marcos, climbs above the level by −0.6 s, so over + drop is the top coverage before the screen (50% at −0.4 s). He slides under around the pick frame, and under + drop, the recorded coverage, is the top coverage from −0.2 s on (83% at the pick frame).

![Example play](screen_coverage/03_outputs/readme/example_play.png)

<br>

## 04 - Results

Held-out log loss on 1,463 screens, lower is better.

| Model | Main curve | Before screen | After screen | Ballhandler's defender | Screener's defender |
| --- | --- | --- | --- | --- | --- |
| **Live transformer** | **1.064** | **1.245** | **0.588** | **0.662** | **0.763** |
| Transformer, no history | 1.071 | 1.249 | 0.588 | 0.666 | 0.769 |
| Logistic baseline | 1.168 | 1.320 | 0.889 | 0.727 | 0.815 |
| In-game tendencies alone | 1.450 | 1.450 | 1.450 | 0.869 | 0.980 |
| League mix of the other games | 1.460 | 1.460 | 1.460 | 0.864 | 1.013 |
| Even split (20% each) | 1.609 | 1.609 | 1.609 | – | – |

* **Top coverage.** Right on 56% of main-curve frames, and on 70.0% at the pick frame against 63.8% for the baseline.

<br>

## 05 - Validation

* **Past-only test.** Scrambling everything after the prediction moment, and earlier screens in the same possession, left all 199 sampled inputs and predictions unchanged.
* **Calibration.** From −0.6 s on, predicted probabilities match outcomes within about 3 points. Earlier, the top coverage's probability is 5 to 8 points too high.
* **Left out.** 33 of 1,496 screens have a screen player untracked and are not graded.

<br>

## 06 - Repo Structure

* `screen_coverage/` pipeline (`01_scripts/`), results (`03_outputs/`) and write-up (`04_docs/`)
* `play_viewer/` and `web/` the play viewer and site
* `data/` and `docs/` SkillCorner's data and documentation, unchanged

<br>

## 07 - Running the Project

Requires R 4.4 and the SkillCorner data in `data/` from [SkillCorner/opendata-basketball](https://github.com/SkillCorner/opendata-basketball).

```r
install.packages(c("data.table", "jsonlite", "shiny", "nnet", "xgboost", "glmnet", "mclust", "lpSolve",
                   "ggplot2", "patchwork", "scales", "digest", "torch"))
torch::install_torch()
```

[`screen_coverage/01_scripts/README.md`](screen_coverage/01_scripts/README.md) lists every command in order, from the repository root.

* `01_inputs/` builds the rows, movement histories and in-game tendencies
* `02_models/` fits the baseline, trains one transformer per held-out game (about 20 minutes each on one CPU thread), tests it and makes it live
* `03_evaluation/` scores it against the comparison models
* `04_site/` writes the site's data and this README's figure

<br>

## 08 - Limitations and Future Work

* **Small sample.** Ten games, about 1,200 training screens per held-out game.
* **Known screen.** The four players in the screen are an input, so a live system would also need to detect the screen coming.
* **Vendor data.** Labels are SkillCorner's, and about 1 in 5 positions are off-camera estimates.
* **Same-possession history.** After an earlier switch in the possession, 28% of screens switch, and I left those screens out of the in-game tendencies on purpose.

If given more time, I would add a step that predicts the screen itself, and link each coverage to the counter and points that followed.

<br>

## 09 - References

* SkillCorner Open Data, Liga ACB 2025-26 tracking and Game Intelligence events ([MIT](LICENSE)).
* Vaswani et al., *Attention Is All You Need* (2017).
