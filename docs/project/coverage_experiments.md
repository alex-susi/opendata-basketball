# Screen coverage · Phase 6 experiments B4, B2 and B5

Coverage product plan, Phase 6. Started 2026-11-27. Each experiment changes one thing against the matched baseline (the live architecture retrained on the episode rows, `docs/project/coverage_evaluation_report.md`) and is judged by the five conditions frozen in `docs/project/coverage_product_task.md` (Evaluation policy).

- **Scripts**
  - `screen_coverage/01_scripts/R/seq_transformer.R` · `dep_show` (B4) and `order` (B5), both off by default so earlier networks are unchanged
  - `screen_coverage/01_scripts/R/pair_geometry.R` · the B2 pair channels
  - `screen_coverage/01_scripts/41_coverage_experiments.R` · builds B2's history cache and runs the checks below. Outputs in `screen_coverage/03_outputs/experiments_phase6/`
  - `screen_coverage/01_scripts/03_train_transformer.R` · `--dep-show`, `--pairs`, `--order=space_first`, each with `--data=episodes_v2`
  - `screen_coverage/01_scripts/40_evaluate_horizons.R` · scores the runs and checks the five conditions (`promotion_check.csv`)
- **Held equal** · episode rows, 1.6 s history, the 12 position inputs in the switch part only, every other input, game splits, main-curve stopping, frames per epoch and four random starts (1–4)

## What each one changes

| Run | Change | Basketball question |
| --- | --- | --- |
| B4 | Two show numbers, show given over and show given under, in place of one | Does the big's show or drop depend on whether the guard went over or under? |
| B2 | Each screen defender's position, distance, relative speed and closing speed to the handler and to the screener, at every history step | Does spelling out who is near whom help tell a show from an exchange? |
| B5 | The ten players compared at every history step first, then each player followed through time | Does following interaction-aware court pictures read the screen better? |

- **B2's channels** · 7 per pair (x, y, distance, two relative speeds, closing speed, a present flag), two pairs per defender, on the handler's defender and the screener's defender only. Closing speed is positive when the two are getting closer, for every pair. A pair with either player missing is zeros with its flag off. These are geometry, no matchup label
- **B5** keeps the same layers and sizes. The player layers run at all nine steps with shared weights

## Checks before training

All pass (`checks.csv`).

| Run | Check | Result |
| --- | --- | --- |
| B4 | A trained matched network with its show weights copied into both show numbers gives the same five probabilities | Identical |
| B4 | A new network starts with the two show numbers equal, and both receive gradient | Yes |
| B2 | Distance and closing speed against raw tracking on 40 sampled frames | Within 4e-14 ft |
| B2 | Closing speed sign · toward +5 ft/s, away −5 ft/s | Correct |
| B2 | Stacked, still players · missing pairs · the other eight rows | Finite zeros · zeros with flag off · zeros |
| B2 | Scrambling every later frame leaves the channels at and before a frame unchanged | Unchanged |
| B5 | Same number of weights as the baseline | 45,347 each |
| B5 | Reordering the other three attackers leaves the forecast unchanged, in both orders | Unchanged |
| B5 | The oldest history step reaches the output | Yes |

| Model | Weights | Seconds per 2,000 rows |
| --- | --- | --- |
| Matched baseline | 45,347 | 0.10 |
| B4 | 45,412 | 0.11 |
| B2 | 45,795 | 0.10 |
| B5 | 45,347 | 0.27 |

## Training

```
Rscript screen_coverage/01_scripts/41_coverage_experiments.R
Rscript screen_coverage/01_scripts/03_train_transformer.R --fold=<game> --data=episodes_v2 --personnel --positions=hard --pos-into=switch --memory=no --seeds=1,2,3,4 --dep-show --out-dir=screen_coverage/02_cache/experiments/coverage_product/b4_s1-4
Rscript screen_coverage/01_scripts/03_train_transformer.R --fold=<game> --data=episodes_v2 --personnel --positions=hard --pos-into=switch --memory=no --seeds=1,2,3,4 --pairs --out-dir=screen_coverage/02_cache/experiments/coverage_product/b2_s1-4
Rscript screen_coverage/01_scripts/03_train_transformer.R --fold=<game> --data=episodes_v2 --personnel --positions=hard --pos-into=switch --memory=no --seeds=1,2,3,4 --order=space_first --out-dir=screen_coverage/02_cache/experiments/coverage_product/b5_s1-4
Rscript screen_coverage/01_scripts/40_evaluate_horizons.R
```

## Results

Scored 2026-11-27 by `40_evaluate_horizons.R`. Outputs in `screen_coverage/03_outputs/evaluation/` (`promotion_check.csv`, `paired_differences.csv`, `horizons.csv`, `switch_alert.csv`, `calibration_main.csv`, `helpful_from.csv`, `by_game.csv`). Lower log loss is better. Differences are the experiment minus the matched baseline, with 95% intervals from resampling screens within games.

- **No experiment is promoted.** B2 passes four of the five conditions and misses the switch-alert condition by one switch
- **B2 is the one real gain.** Spelling out who is near whom sharpens the read after the screen, by a lot
- **B4 and B5 add nothing.** Both score a little worse than the matched baseline, inside or near random-start noise
- **No combinations are run.** B25 and B245 would add B4 or B5 to B2, and neither earned a place on its own

### Promotion conditions

| Condition | B4 | B2 | B5 |
| --- | --- | --- | --- |
| Main-curve difference (interval) | +0.004 (−0.002 to +0.009) | **−0.008 (−0.014 to −0.002)** | +0.006 (−0.002 to +0.013) |
| 1 · Interval entirely below 0 | No | Yes | No |
| 2 · Better in at least 6 of 10 games | Yes (6) | Yes (6) | No (4) |
| 3 · Neither secondary score worse | No | Yes | No |
| 4 · Calibration error rises 0.02 or less | Yes (0.026) | Yes (0.020) | Yes (0.023) |
| 5 · Switches alerted by +0.5 s at 10% false alerts don't drop (matched 105) | No (98) | **No (104)** | Yes (105) |
| Gain bigger than random-start noise (0.0046) | No | Yes (0.0077) | No |

- The random-start check (matched with starts 5–8) moves the switch count by 3 (108 vs 105). B2's shortfall of one switch is inside that noise, but the frozen rule has no noise allowance and the result stands

### Scores

| Model | Main curve | Before the marker | Review stretch | Calibration error |
| --- | --- | --- | --- | --- |
| Live | 1.118 | 1.161 | 0.840 | 0.026 |
| Matched | 1.128 | 1.175 | 0.848 | 0.024 |
| B4 | 1.132 | 1.178 | 0.853 | 0.026 |
| B2 | **1.121** | 1.173 | **0.820** | **0.020** |
| B5 | 1.134 | 1.180 | 0.860 | 0.023 |

- **B2 against matched** · main −0.008, before the marker −0.002 (−0.010 to +0.005), review stretch −0.029 (−0.040 to −0.019) and better in all 10 games on the review stretch
- **B2 against live** · about level on the main curve (+0.003, −0.008 to +0.015) and better on the review stretch (−0.021, −0.035 to −0.007). Live stays a little better before the marker
- **Where B2's gain sits** · mostly the screener's-defender part and the handler's-defender part after the screen. The switch part is a touch worse (+0.004 main, +0.006 before the marker, both intervals crossing 0)

### By time from the marker

| Time | Live | Matched | B4 | B2 | B5 |
| --- | --- | --- | --- | --- | --- |
| −0.8 s | 1.304 | 1.312 | 1.312 | 1.315 | 1.313 |
| −0.4 s | 1.123 | 1.141 | 1.142 | 1.138 | 1.146 |
| Marker | 0.861 | 0.881 | 0.887 | 0.863 | 0.892 |
| +0.4 s | 0.751 | 0.738 | 0.743 | **0.687** | 0.754 |
| +0.8 s | 0.817 | 0.733 | 0.734 | **0.628** | 0.746 |
| +1.2 s | 1.011 | 0.823 | 0.826 | **0.690** | 0.823 |
| +1.52 s | 1.198 | 0.958 | 0.961 | **0.837** | 0.947 |

- Top-coverage-right at +0.8 s · matched 72%, B2 77%
- Before the screen B2 reads the same as matched. The pair channels pay off once the big has shown or dropped and the guard has gone over or under
- The common cohort (1,306 screens present at every time to +0.8 s) gives the same picture, so this is no change in which screens are left

### Switch alerts (10% false-alert point)

| Model | By the marker | By +0.5 s | By +1.5 s | Never | Median first alert |
| --- | --- | --- | --- | --- | --- |
| Live | 53 | 93 | 124 | 94 | +0.12 s |
| Matched | 66 | 105 | 139 | 79 | +0.08 s |
| B4 | 62 | 98 | 142 | 76 | +0.16 s |
| B2 | 49 | 104 | **171** | **47** | +0.28 s |
| B5 | 60 | 105 | 143 | 75 | +0.16 s |

- Out of 218 switches. B2 catches 32 more switches by +1.5 s and misses 32 fewer altogether, at the same false-alert rate
- B2 is later on the earliest switches. It has 17 fewer alerts by the marker, and its first alert comes 0.2 s later at the median
- At the 20% point B2 has 90 by the marker (matched 110), 135 by +0.5 s (matched 134) and 182 by +1.5 s (matched 168)

### Helpful from

| Model | Screens with a time | Share | Median time |
| --- | --- | --- | --- |
| Live | 742 | 50% | −0.28 s |
| Matched | 772 | 52% | −0.24 s |
| B4 | 779 | 52% | −0.28 s |
| B2 | **863** | **58%** | −0.20 s |
| B5 | 756 | 51% | −0.28 s |

- B2 gains in every coverage, most in switch (39% vs 30%) and over + show (67% vs 60%). The extra screens come in later, so its median time is a little later

### Reading the results

- **B2.** The geometry the model already had, written out as defender-to-handler and defender-to-screener distance and closing speed, makes the read after the screen much sharper. It helps most where the coverage shows itself through spacing (show vs drop, over vs under). It costs a little on the very first switch signals, which likely come from the matchup flip and the guard's path more than from distances
- **B4.** One show number appears to be enough. Splitting show by over or under gave the network more to fit and no better reads
- **B5.** Comparing the ten players first and then following them through time gave no gain and costs 2.6× the time per prediction
- **What this means for the product.** Under the frozen rule nothing is promoted. B2 is the best-supported change, with the early-switch cost as the thing to fix

### Owner decision (2026-11-28)

- The owner made B2 the live model, accepting the one-switch shortfall on condition 5
- `42_test_past_only_episodes.R` passed 199 of 199 rows before promotion. `43_promote_pairs.R` promoted it and froze release `live_2026-11-28_pairs`
- On the 1,463 graded screens and the old main curve it scores 1.123 against 1.117 for the model it replaced, within noise. After the screen 0.685 against 0.788

### Not yet run

- `05_test_past_only.R` on B4 and B5 (B2 was tested with `42_test_past_only_episodes.R` before promotion)
- Any diagnostic that uses Pass 2 review data
