# Screen coverage · Phase 5 evaluation report

Coverage product plan, Phase 5. Written 2026-11-27. Scored under the evaluation policy in `docs/project/coverage_product_task.md` (Evaluation policy), frozen before any score below was seen. No model was retrained or changed.

- **Scripts**
  - `screen_coverage/01_scripts/39_episode_predictions.R` · builds every model input on the episode rows and runs the forecasts. Caches in `screen_coverage/02_cache/episodes_v2/`
  - `screen_coverage/01_scripts/40_evaluate_horizons.R` · the evaluator. Outputs in `screen_coverage/03_outputs/evaluation/`
- **Rows** · episode rules version 2, −2 s to +1.5 s, stopped at the handler's pass, the next screen, a dead ball or the chance end. 124,664 eligible rows over all 1,496 five-coverage screens
- **Forecasts**, each held out by game
  - Live · the frozen release `live_2026-11-19_switch_positions`, its saved networks rerun on the new rows. Trained on the old rows (−2 s to +1 s, 1,463 screens) only
  - Logistic · the logistic baseline refitted on the eligible rows, each screen weighted 1
  - So far · the defense's earlier coverages tonight alone
- **Matched baseline (5b)** · the same transformer retrained on the episode rows, the reference for every Phase 6 candidate. Results in the last sections

## Build checks

| Check | Result |
| --- | --- |
| Logistic inputs on the old rows | Identical to the cache |
| Ten-player rosters and histories on the old screens | Identical to the cache |
| Context (time to act, coverages so far, closeness, closest-approach memory) on the old rows | Identical |
| Switch-part position groups on the old screens | Identical |
| Live networks rerun on the old rows | Saved probabilities back within 7e-8 in all 10 games |
| Old main-curve score | 1.117, as published |
| Eligible rows needing the 0.24 s level-change fallback | 0 |

## Scores

Joint log loss, lower is better. Differences are paired by screen against the live model, with a 95% interval from resampling whole games.

| Score | Screens | Live | Logistic | Logistic − live | Games where logistic is worse | So far |
| --- | --- | --- | --- | --- | --- | --- |
| **Main curve (primary)** | 1,493 | **1.118** | 1.205 | +0.087 (+0.059 to +0.114) | 9 of 10 | 1.451 |
| −1 s to the pick marker | 1,490 | 1.161 | 1.252 | +0.090 (+0.055 to +0.121) | 9 | 1.451 |
| −0.28 to +0.52 s | 1,494 | 0.840 | 0.959 | +0.119 (+0.096 to +0.141) | 10 | 1.451 |
| Old cohort main curve (legacy) | 1,463 | 1.117 | 1.206 | +0.088 | 9 | 1.448 |

- **The live model leads on every score** · by about 0.09 on the primary score, in 9 of 10 games. Game 188630 is the exception (1.268 against 1.263)
- **Each defender on the main curve** · ball handler's defender 0.695 (logistic 0.742), screener's defender 0.793 (0.847), switch or not 0.370 (0.385)
- **Brier on the main curve** · 0.577 (logistic 0.619)
- **Screens with no row in a score's window** · 3 for the main curve, 6 before the marker, 2 for the review stretch. Their episodes stop or lose tracking too early
- **The screens the live model never saw** · 30 of the 33 have main-curve rows and score 1.083, against 1.118 on the old cohort's screens

## Horizons

The live model. Time-specific counts every screen eligible at that moment. The common cohort is the 1,306 screens eligible at every horizon from −0.8 to +0.8 s.

| Time | Screens | Log loss | Top coverage right | Common cohort log loss | Common cohort top right |
| --- | --- | --- | --- | --- | --- |
| −0.8 s | 1,473 | 1.304 | 46% | 1.315 | 45% |
| −0.4 s | 1,483 | 1.123 | 54% | 1.138 | 53% |
| Pick marker | 1,490 | 0.861 | 67% | 0.874 | 66% |
| +0.4 s | 1,449 | 0.751 | 72% | 0.751 | 72% |
| +0.8 s | 1,328 | 0.817 | 68% | 0.814 | 69% |
| +1.2 s | 1,142 | 1.011 | 63% | — | — |
| +1.52 s | 1,008 | 1.198 | 58% | — | — |

- **The read sharpens up to about +0.4 s, then fades** · log loss rises from 0.75 at +0.4 s to 1.20 at +1.52 s. The common cohort shows the same turn by +0.8 s, so it is no change in which screens remain
- **Why it fades** · the live model was trained on frames up to +1 s and stopped on the main curve, which gives no weight after +0.5 s. Frames after that were never part of what it was tuned for. The retrained matched baseline (5b) learns them
- **The logistic baseline fades less** · 1.174 at +1.52 s against 1.198, after trailing at every earlier horizon. It was refitted on the new rows
- **Coverage mix shifts late** · by +1.52 s switches are 16.7% of the remaining screens (14.4% at −0.8 s) and over + shows 30.1% (33.8%), since passes end more show episodes early

## Calibration

The top coverage's stated chance against how often it was right. Calibration error weighted by frames.

| Span | Live | Logistic | So far |
| --- | --- | --- | --- |
| −2 to −1 s | 0.084 | 0.087 | 0.037 |
| −1 s to the marker | 0.029 | 0.024 | 0.038 |
| Marker to +0.5 s | 0.056 | 0.088 | 0.039 |
| +0.5 to +1.5 s | 0.026 | 0.047 | 0.047 |
| **Main curve** | **0.026** | 0.017 | 0.040 |

- **Early on the live model overstates** · from −2 to −1 s a stated 55% leader is right 43% of the time and a stated 74% leader 67%, the same pattern the 2026-11-15 check found
- **After the marker it understates** · a stated 55% leader is right 61% of the time, a stated 85% leader 93%
- **The logistic baseline is slightly better calibrated on the main curve** (0.017 against 0.026), with a worse loss

## Clear favorite

Chosen per game from the other nine games' held-out forecasts. Target · the favorite is right at least 75% of the time on main-curve frames.

| | Live | Logistic |
| --- | --- | --- |
| Rule chosen in every game | 60% and a 20-point lead | 60% and a 20-point lead |
| Right on the other nine games when chosen | 74–75% | 73–76% |
| Right on the held-out game | 69–81% | 67–90% |
| Main-curve frames with a favorite, held-out | 31–48% | 17–40% |
| Card's 45% and 10 points · right | 56–73% | 57–70% |
| Card's 45% and 10 points · frames with a favorite | 61–76% | 47–69% |

- **The 75% target is only reached at the strictest rule in the candidate list** · in most games the other nine fall just short (73.6–74.8%), so the policy's fallback (the strictest rule) applies. Either way the same rule is used
- **The card's current rule names a favorite on about two frames in three and is right about 64% of the time** · a coach reading "favored" today should expect it to be wrong about one time in three
- **Choosing a new card rule is the owner's call** · options are adopting 60% and 20 points, or a lower target. Widening the candidate list would change the frozen policy and needs the owner's sign-off

## Forecast helpful from

Under each game's chosen rule (60% and a 20-point lead), held until +0.48 s or the screen's stop.

| Recorded coverage | Screens | Live · with a time | Median | By −0.9 s | By the marker | Logistic · with a time |
| --- | --- | --- | --- | --- | --- | --- |
| All | 1,496 | 742 (50%) | −0.28 s | 12% | 36% | 551 (37%) |
| Over + drop | 496 | 345 (70%) | −0.36 s | 16% | 56% | 264 (53%) |
| Over + show | 502 | 305 (61%) | −0.48 s | 21% | 46% | 234 (47%) |
| Under + drop | 167 | 39 (23%) | +0.04 s | 1% | 11% | 15 (9%) |
| Switch | 218 | 42 (19%) | +0.22 s | 0% | 6% | 27 (12%) |
| Under + show | 113 | 11 (10%) | +0.12 s | 0% | 4% | 11 (10%) |

- **Half the screens get a helpful read, mostly the two over coverages** · switches and the under coverages rarely become a clear, held favorite, and when they do it is after the marker
- **Leans from personnel are rare** · 149 of the 742 helpful-from times come before the handler and screener are within 15 ft. 145 of those have a big among the four screen players. Only 4 come from screens with no big
- **The Pass 1 stamps** (median −0.08 s over 28 plays) are compared with this rule after Pass 2

## Switch alert

P(switch) held at or above a threshold for 0.2 s. Thresholds chosen per game from the other nine games so that 10% (or 20%) of non-switch screens get an alert by +0.5 s.

| | Live 10% | Live 20% | Logistic 10% | Logistic 20% |
| --- | --- | --- | --- | --- |
| Threshold | 0.39–0.42 | 0.28–0.31 | 0.35–0.38 | 0.27–0.28 |
| Switches alerted by the marker (of 218) | 53 | 110 | 37 | 72 |
| By +0.5 s | 93 | 131 | 97 | 129 |
| By +1.5 s | 124 | 157 | 159 | 178 |
| Never | 94 | 61 | 59 | 40 |
| False alerts by +0.5 s (of 1,278) | 126 | 252 | 125 | 241 |
| Median first alert | +0.12 s | −0.40 s | +0.36 s | +0.12 s |
| Median first alert − matchups hand-over | −1.00 s | −1.64 s | −0.70 s | −0.96 s |

- **At one false alert in ten, the live model flags 43% of switches by +0.5 s** · and 24% by the marker
- **It alerts about a second before the matchups table records the exchange** · this is a forecast. It does not show the defenders have exchanged yet
- **After +0.5 s the logistic baseline catches more switches** (159 against 124 by +1.5 s). The live model's late fade shows here too
- **The so-far shares alone** alert on 45 switches, all before the marker (−1.84 to −0.12 s), from the defense's switching earlier in the game

## Matched baseline (5b)

The live architecture and settings retrained on the episode rows (`03_train_transformer.R --data=episodes_v2`). Training and validation use only eligible rows, from −2 s to +1.5 s and stopped at the handler's pass. Stopping still uses the main curve. Two runs of four random starts each, to measure how much a retrain alone moves the scores. Folds in `02_cache/experiments/coverage_product/matched_v2_s1-4/` and `matched_v2_s5-8/`, about 35 minutes per fold.

| Score | Live | Matched, starts 1–4 | Matched − live | Games worse | Matched, starts 5–8 | Starts 5–8 − starts 1–4 |
| --- | --- | --- | --- | --- | --- | --- |
| **Main curve (primary)** | 1.118 | **1.128** | +0.011 (+0.004 to +0.018) | 7 of 10 | 1.124 | −0.005 (−0.012 to +0.003) |
| −1 s to the pick marker | 1.161 | 1.175 | +0.014 (+0.007 to +0.021) | 9 | 1.170 | −0.006 (−0.014 to +0.002) |
| −0.28 to +0.52 s | 0.840 | 0.848 | +0.008 (−0.002 to +0.017) | 7 | 0.849 | 0.000 (−0.010 to +0.011) |
| Old cohort main curve | 1.117 | 1.130 | +0.013 (+0.006 to +0.019) | 8 | 1.125 | −0.005 |

- **Retraining on the episode rows costs about 0.01 on the main curve** · almost all of it in the ball handler's defender (+0.010). The screener's defender (−0.001) and switch or not (+0.001) are unchanged
- **A likely reason, untested** · each epoch still draws 3 frames per screen, now spread over −2 s to +1.5 s, so fewer training frames fall where the main curve puts its weight
- **What it gains is the late read**

| Time | Live log loss | Matched log loss | Live top right | Matched top right |
| --- | --- | --- | --- | --- |
| −0.4 s | 1.123 | 1.141 | 54% | 54% |
| Pick marker | 0.861 | 0.881 | 67% | 66% |
| +0.4 s | 0.751 | 0.738 | 72% | 72% |
| +0.8 s | 0.817 | 0.733 | 68% | 72% |
| +1.2 s | 1.011 | 0.823 | 63% | 68% |
| +1.52 s | 1.198 | 0.958 | 58% | 64% |

- **The fade after +0.4 s is mostly gone** · the matched baseline holds its read through +0.8 s and stays well ahead of the live model to +1.52 s
- **Switch alert at 10% false alerts** · 105 of 218 switches by +0.5 s (live 93), 66 by the marker (53), 139 by +1.5 s (124), 79 never (94). Same false-alert rate
- **Forecast helpful from** · 772 screens (52%, live 50%), median −0.24 s
- **Calibration on the main curve** · 0.024 (live 0.026)
- **Clear favorite** · the same rule (60% and a 20-point lead) is chosen in every game, right about 74% of the time held out, as with the live model
- **Random starts alone move the primary score by about 0.005** · starts 5–8 score 1.124 against 1.128. A Phase 6 gain has to clear that
- **Not rerun** · the past-only test (`05_test_past_only.R`) on the retrained networks. The architecture and inputs are unchanged and the inputs are past-only by construction, so the test is expected to hold. It runs before any promotion

## What this settles and what is open

- **One evaluator** produces the probability, timing, alert, eligibility and calibration reports for the unchanged live model, under a frozen policy, reproducing the old scores exactly
- **The matched baseline** (starts 1–4, main curve 1.128) is the reference for Phase 6. A candidate's gain is measured against it, and random starts alone move it by about 0.005
- **The live model is the better forecaster on every primary and secondary score**, with the weakest spots unchanged (switch and under + show)
- **The live model's read fades after +0.4 s** on frames it was never tuned for. The matched baseline, retrained on the episode rows, keeps the late read and alerts on more switches, and gives up about 0.01 on the main curve
- **Open for the owner**
  - The card's clear-favorite rule (the current 45% and 10 points is right about 64% of the time)
  - Which model the card shows from +0.5 s to +1.5 s. The live model stays live until a Phase 6 promotion, and the matched baseline reads the late frames better
- **Waits for Pass 2** · the helpful-from check against the stamps and errors by reviewed pattern
