# Predicting Pick-and-Roll Coverage Before the Screen

[![Site](https://img.shields.io/badge/Play%20Viewer-Live%20Site-blue)](https://alex-susi.github.io/opendata-basketball/#/coverage-model)
[![R](https://img.shields.io/badge/R-data.table%20%7C%20nnet%20%7C%20torch-276DC3)](https://www.r-project.org/)
[![Data](https://img.shields.io/badge/Data-SkillCorner%20Open%20Data-orange)](https://github.com/SkillCorner/opendata-basketball)
[![License](https://img.shields.io/badge/License-MIT-lightgrey)](LICENSE.md)


## 01 - Overview

Over · show and over · drop are 67% of ball screens in these ten games, so "always over" is right two times in three. This project tests whether the ten players' movement predicts the coverage better than that **before** the screen is set.

I built a transformer that takes the last 1.6 s of all ten players' movement and outputs a probability for each of five coverages every 0.04 s, from 2 s before the screen to 1.5 s after. Every input is past-only, no input gives when the screen will be set, and each game is predicted by a model trained without it. The intended user is a ball handler, scout or film room deciding how a screen will be defended, and how early the defense shows it.

The **[Play Viewer](https://alex-susi.github.io/opendata-basketball/#/coverage-model)** shows the live prediction on every screen, with the full write-up on its Screen Coverage Model tab.

> SkillCorner open data, 10 Liga ACB 2025-26 games. Coverage labels are SkillCorner's (`bhrDefType`, `scrDefType`). Live model since 2026-11-30.

<br>

## 02 - Key Findings

1. The transformer beats a logistic baseline at every stage. Main-curve log loss is 0.118 lower, 95% CI [0.098, 0.136] from resampling whole games, and better in all 10 games both before and after the screen.

2. The screener's defender is predictable early. Before the screen the model gets show, drop or switch right 59.0% of the time, against 51.5% for the defense's in-game tendencies.

3. The ball handler's defender barely beats "always over", 68.3% against 67.0%.

4. Each defender's **level** (distance from the hoop minus the screener's) is the input the baseline relies on most. Above the screen means over or show, below means under or drop.

5. Switches (26% recall) and under + show (20%) are mostly missed. A switch looks like over until the hand-over, a median 0.6 to 0.9 s after the pick frame. With a guard guarding the screener the model catches 43% of switches, against 17% with a big.

<br>

## 03 - Methodology

1. **Screens.** 1,463 graded screens with all four screen players tracked from −2 s to +1 s. Over + show 34%, over + drop 33%, switch 15%, under + drop 11%, under + show 8%. Ice (14) and blitz (4) are too rare to learn.

2. **Inputs.**
   * Every player at 9 moments back to 1.6 s ago, with 23 measures each (role, position relative to the screener and handler, level, level change, speed). From the pick frame on, level and position are also measured from the screen spot.
   * For the two screen defenders, gap, distance and closing speed to the handler, the screener and the screen spot.
   * Time to act, the defense's in-game tendencies and handler-to-screener closeness.
   * For the switch output only, whether each screen player is a guard, wing or big.
   * No names, no ball, nothing after the prediction moment.

3. **Transformer.** Attention runs along each player's 9 moments, then across the ten players. The four screen players' rows feed three yes/no outputs (a switch, the ball defender going under, the big showing), which give the five coverages. About 46,200 weights, regularised with dropout, weight decay, early stopping and four averaged random starts.

4. **Baseline.** Multinomial logistic regression on 26 numbers about the same four players.

5. **Grading.** Leave one game out. A fixed **main curve** weights each frame, with full weight from −0.9 s (the screen is obvious) to +0.24 s (the handler comes off the screener's shoulder). These are the moments a prediction can still change the handler's decision.

<br>

### Example Play

Fall's screen for Marcos, Barcelona vs Gran Canaria. Jefferson climbs above the level, so over + drop leads before the screen (56% at −0.4 s). He slides under around the pick frame, and under + drop, the recorded coverage, is the top coverage from −0.2 s (67% at +0.4 s).

![Example play](screen_coverage/03_outputs/readme/example_play.png)

<br>

## 04 - Results

The transformer beats the baseline at every stage. Held-out log loss on 1,463 screens, lower is better.

| Model | Main curve | Before screen | After screen | Ball handler's defender | Screener's defender |
| --- | --- | --- | --- | --- | --- |
| **Live transformer** | **1.075** | **1.251** | **0.601** | **0.671** | **0.768** |
| Logistic baseline | 1.192 | 1.336 | 0.900 | 0.735 | 0.838 |
| League mix of the other games | 1.460 | 1.460 | 1.460 | 0.864 | 1.013 |
| Even split (20% each) | 1.609 | 1.609 | 1.609 | – | – |

* **Top coverage.** Right on 56% of main-curve frames, and on 69.4% at the pick frame against 61.4% for the baseline.

<br>

## 05 - Validation

* **Past-only test.** Scrambling everything after the prediction moment left all 199 sampled inputs and predictions unchanged.
* **Calibration.** From −0.6 s on, stated probabilities match outcomes within about 4 points. Earlier, the top coverage is 5 to 7 points too high.
* **Left out.** 33 of 1,496 screens lose a screen player's tracking and are not graded.

<br>

## 06 - Repo Structure

* `screen_coverage/` pipeline (`01_scripts/`), results (`03_outputs/`) and write-up (`04_docs/`)
* `play_viewer/` and `web/` the play viewer and site
* `data/` and `docs/` SkillCorner's data and documentation, unchanged

<br>

## 07 - Running the Project

Requires R 4.4 and the SkillCorner data in `data/` from [SkillCorner/opendata-basketball](https://github.com/SkillCorner/opendata-basketball).

```r
install.packages(c("data.table", "jsonlite", "nnet", "shiny", "xgboost",
                   "ggplot2", "patchwork", "torch"))
torch::install_torch()
```

Build the inputs from the repository root.

```bash
Rscript play_viewer/01_app/build_cache.R
Rscript web/scripts/explore/build.R --bundles
Rscript screen_coverage/01_scripts/01_logistic_baseline.R
Rscript screen_coverage/01_scripts/02_build_sequences.R
Rscript screen_coverage/01_scripts/28_fold_positions.R
Rscript screen_coverage/01_scripts/29_build_personnel.R
Rscript screen_coverage/01_scripts/39_episode_predictions.R
Rscript screen_coverage/01_scripts/41_coverage_experiments.R
Rscript screen_coverage/01_scripts/46_trailing_motion.R
Rscript screen_coverage/01_scripts/57_screen_spot_cache.R
```

Train one model per held-out game (about 25 minutes each on one CPU thread).

```r
for (g in jsonlite::fromJSON("data/matches.json")$id) {
  system2("Rscript", c("screen_coverage/01_scripts/03_train_transformer.R", paste0("--fold=", g),
                       "--data=episodes_v2", "--personnel", "--positions=hard", "--pos-into=switch",
                       "--memory=no", "--seeds=1,2,3,4", "--pairs", "--motion=trailing", "--drop=turn", "--spot",
                       "--out-dir=02_cache/experiments/coverage_product/b2_trailing_noturn_spot_s1-4"))
}
```

Test, make live, score and draw.

```bash
Rscript screen_coverage/01_scripts/42_test_past_only_episodes.R --run=b2_trailing_noturn_spot_s1-4
Rscript screen_coverage/01_scripts/58_promote_spot.R
Rscript screen_coverage/01_scripts/04_evaluate.R
Rscript screen_coverage/01_scripts/14_weighted_scores.R
Rscript screen_coverage/01_scripts/15_calibration.R
Rscript screen_coverage/01_scripts/22_confusion_matrices.R
Rscript screen_coverage/01_scripts/25_example_play.R
Rscript screen_coverage/01_scripts/27_readme_figure.R
```

<br>

## 08 - Limitations and Future Work

* **Small sample.** Ten games, about 1,200 training screens per held-out game.
* **Known screen.** The model is told which four players form the screen. A live system would also need to detect it coming.
* **Vendor data.** Labels are SkillCorner's, and about 1 in 5 positions are off-camera estimates.
* **Switch history.** After an earlier switch in the possession, 27% of screens switch and the model averages 19%.

If given more time, I would give the model the possession's earlier actions (an earlier switch, a cross-match, an earlier ball screen), which are now the largest switch signals it does not see.

<br>

## 09 - References

* SkillCorner Open Data, Liga ACB 2025-26 tracking and Game Intelligence events ([MIT](LICENSE)).
* Vaswani et al., *Attention Is All You Need* (2017).
