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

## Trailing motion inputs on B2

Set up 2026-11-28, approved and trained the same day (runs `b2_trailing_s1-4` and `b2_trailing_s5-8`). Made live the same night (owner), starts 1–4, by `47_promote_trailing.R` as release `live_2026-11-28_trailing`. B2 (live) with every speed-based input measured over the site's shorter spans (`web/src/lib/motion.ts`), made past-only, on the same raw positions. History spacing stays 9 moments 0.2 s apart, so this tests the input change alone.

- **Scripts**
  - `screen_coverage/01_scripts/R/past_only.R` · `sequence_base(..., motion = "trailing")`. The default `"step"` rebuilds the live histories exactly
  - `screen_coverage/01_scripts/46_trailing_motion.R` · builds `02_cache/episodes_v2/sequences_pairs_trailing.rds` and runs the checks below. Outputs in `screen_coverage/03_outputs/experiments_motion/`
  - `screen_coverage/01_scripts/03_train_transformer.R --motion=trailing` (with `--data=episodes_v2 --pairs`) and `42_test_past_only_episodes.R`, which reads the run's motion rules
- **Held equal** · B2's architecture and flags, episode rows, 9 moments 0.2 s apart, positions with the same 2-frame backward fill, every position-only input, context, the 12 position inputs, game splits, main-curve stopping, frames per epoch and starts 1–4

### Notation

- Frame t at 25 fps, so one frame is 0.04 s. Every formula uses frames at or before t
- p = (x, y) is a player's raw position in feet (no averaging). H is the ball handler, S the screener
- D = distance to the hoop = √((40.76 − x)² + y²). Level L = D − D^S (+ above the screener's level, − below)
- v = (vx, vy) is a velocity, s = |v| a speed
- Mirroring of y, rel_y, rel_h_y and vy (screener on the y ≥ 0 side) is applied after, exactly as before

### Inputs that change

| Input | Before (live) | After (trailing) |
| --- | --- | --- |
| vx, vy | v_t = (p_t − p_{t−5}) / 0.2 | v_t = (p_t − p_{t−2}) / 0.08, scaled down to speed 35 if faster, direction kept |
| speed | s_t = \|(p_t − p_{t−5}) / 0.2\| | s_t = min(\|(p_t − p_{t−2}) / 0.08\|, 35) |
| accel | (s_t − s′) / 0.2, where s′ = \|(p_{t−5} − p_{t−10}) / 0.2\| | (s_t − s_{t−4}) / 0.16, held between −40 and +40, where s_{t−4} = min(\|(p_{t−4} − p_{t−6}) / 0.08\|, 35) |
| turn | angle between v_t and (p_{t−5} − p_{t−10}) / 0.2, in degrees. 0 if either speed is under 1 ft/s | angle between v_t and v_{t−4} = (p_{t−4} − p_{t−6}) / 0.08, in degrees. 0 if either speed is under 1 ft/s |
| lvl_v | (L_t − L_{t−5}) / 0.2 | (L_t − L_{t−2}) / 0.08 |
| present | positions exist at t, t−5 and t−10 | positions exist at t, t−2, t−4 and t−6 |
| Pair vx, vy (B2) | v^A_t − v^D_t with 0.2 s velocities | v^A_t − v^D_t with the 0.08 s velocities above |
| Pair close (B2) | (d_{t−5} − d_t) / 0.2, d = attacker-to-defender distance | (d_{t−2} − d_t) / 0.08 |
| Pair ok (B2) | both players present (old rule) | both players present (new rule) |

- A player who is not present gets zeros in every input, as before
- Acceleration and turn compare the velocity now with the velocity 4 frames earlier, which matches the site's 0.16 s acceleration span. The two velocity windows sit 2 frames apart, so they don't overlap

### Inputs that don't change

| Input | Formula (before and after) |
| --- | --- |
| x, y | x_t, y_t |
| rel_x, rel_y | x_t − x^S_t, y_t − y^S_t |
| rel_h_x, rel_h_y | x_t − x^H_t, y_t − y^H_t |
| hoop_dist | D_t |
| lvl | L_t |
| lvl_hold | seconds on the same side of the screener's level (above +0.5 ft, level, below −0.5 ft), up to 1.6 s |
| Pair x, y, d (B2) | attacker minus defender position, and their distance, at t |
| Context | time to act, the defense's calls so far, closeness, closest handler-screener distance in the last 2 s and seconds since |
| 12 position inputs | guard, wing or big for the four screen players |

### How close this is to the site

| | Site (centred, for watching) | Model (trailing, past-only) |
| --- | --- | --- |
| Positions | averaged over frames i−1, i, i+1 | raw (owner's choice) |
| Speed at frame i | averaged positions at i+1 and i−1, over 0.08 s | raw positions at t and t−2, over 0.08 s |
| Acceleration at frame i | speeds at i+2 and i−2, over 0.16 s | speeds at t and t−4, over 0.16 s |
| Past the caps (35 ft/s, 40 ft/s²) | left blank | held at the cap |

- Same spans as the site, shifted back so nothing after t is read
- A blank has no slot in the model's inputs, so values past a cap are held at the cap. This touches 3 in a million speeds and 15 in 100,000 accelerations

### Checks before training

All pass (`checks.csv`).

| Check | Result |
| --- | --- |
| The step rules rebuild the cached live histories | Identical |
| Position-only inputs where a player is present under both rules | Identical |
| Velocity, speed, acceleration and level speed against raw tracking, 60 sampled frames | Within 1e-14 |
| Pair distance and closing speed against raw tracking, 40 sampled frames | Within 1e-13 |
| Steady 12 ft/s run | Speed 12, acceleration 0, turn 0 |
| Steady speed-up of 10 ft/s² | Acceleration 10 |
| 90° cut 3 frames before the frame | Turn 90 |
| 3 ft tracking jump | Speed and vx held at 35, acceleration at 40 |
| Scrambling every later frame | Values at and before the frame unchanged |
| Player-frames present under one rule only | 3,580 gained, 28 lost (of 2.1 million stored) |

### What the tracking showed

Measured on the 2.07 million positions the episode histories read.

| | Live (0.2 s) | Trailing (0.08 s) |
| --- | --- | --- |
| Speed, median · 90th · 99th · 99.9th percentile (ft/s) | 4.7 · 11.7 · 16.6 · 19.7 | 4.7 · 11.7 · 16.5 · 19.7 |
| Acceleration size, median · 90th · 99th · 99.9th (ft/s²) | 2.4 · 7.7 · 15.2 · 22.2 | 2.5 · 8.0 · 16.2 · 25.0 |
| Share past the 40 ft/s² cap | 0.006% | 0.015% |

- The positions the model reads are already smooth. Frame-to-frame jitter is about 0.006 ft, so measuring over 0.08 s adds almost no noise
- Backward fills are rare (10 in a million positions), so dividing by the nominal 0.08 s is safe

### Training

```
Rscript screen_coverage/01_scripts/03_train_transformer.R --fold=<game> --data=episodes_v2 --personnel --positions=hard --pos-into=switch --memory=no --seeds=1,2,3,4 --pairs --motion=trailing --out-dir=screen_coverage/02_cache/experiments/coverage_product/b2_trailing_s1-4
Rscript screen_coverage/01_scripts/42_test_past_only_episodes.R --run=b2_trailing_s1-4
# the second set swaps in --seeds=5,6,7,8 and b2_trailing_s5-8
Rscript screen_coverage/01_scripts/40_evaluate_horizons.R
```

- Compared with `b2_s1-4` (same starts) under the frozen promotion conditions

### Results

Trained 2026-11-28 (10 folds × starts 1–4, 30 min with all ten in parallel). Scored by `40_evaluate_horizons.R`, which now pairs every model against B2 as well. Lower log loss is better. Intervals resample whole games.

- **Trailing B2 beats B2 on every score, in every game on the main curve.** The gain is about 5 times the size of random-start noise
- **It passes all five frozen promotion conditions** against the matched baseline, the first run to do so
- **Past-only test passes** · `42_test_past_only_episodes.R --run=b2_trailing_s1-4`, 199 of 199 rows. Scrambling the prediction frame changed the pair channels on 198 of 198 rows with a pair present

| Score (joint log loss) | B2 (live) | Trailing B2 | Difference (interval) | Games worse |
| --- | --- | --- | --- | --- |
| Main curve | 1.121 | **1.098** | −0.023 (−0.028 to −0.017) | 0 of 10 |
| Even −1 s to marker | 1.173 | **1.146** | −0.027 (−0.034 to −0.020) | 0 |
| Even −0.3 to +0.54 s | 0.820 | **0.791** | −0.029 (−0.036 to −0.021) | 0 |
| Old cohort, old main curve | 1.123 | **1.100** | −0.022 (−0.028 to −0.017) | 0 |

| Part of the read (main curve) | Difference against B2 (interval) | Games worse |
| --- | --- | --- |
| Ball defender (over, under, switch) | −0.012 (−0.015 to −0.007) | 1 |
| Big (show, drop, switch) | −0.014 (−0.018 to −0.011) | 0 |
| Switch or not | −0.003 (−0.005 to −0.001) | 2 |
| Brier | −0.011 (−0.014 to −0.008) | 0 |

### Promotion conditions

| Condition | B2 | Trailing B2 |
| --- | --- | --- |
| Main-curve difference against matched (interval) | −0.008 (−0.014 to −0.002) | **−0.030 (−0.038 to −0.024)** |
| 1 · Interval entirely below 0 | Yes | Yes |
| 2 · Better in at least 6 of 10 games | Yes | Yes |
| 3 · Neither secondary score worse | Yes | Yes |
| 4 · Calibration error rises 0.02 or less (matched 0.024) | Yes (0.020) | Yes (0.017) |
| 5 · Switches alerted by +0.5 s at 10% false alerts don't drop (matched 105) | No (104) | **Yes (110)** |
| Gain bigger than random-start noise (0.0046) | Yes | Yes |

### Over time

| Time from the marker | B2 log loss | Trailing log loss | B2 top call right | Trailing top call right |
| --- | --- | --- | --- | --- |
| −0.8 s | 1.315 | **1.301** | 46.1% | **47.5%** |
| −0.4 s | 1.138 | **1.104** | 55.2% | **56.1%** |
| Marker | 0.863 | **0.828** | 66.9% | **68.3%** |
| +0.4 s | 0.687 | **0.671** | 73.2% | **74.7%** |
| +0.8 s | 0.628 | **0.610** | 76.6% | **76.9%** |
| +1.2 s | 0.690 | **0.670** | 74.2% | **74.6%** |
| +1.52 s | 0.837 | **0.826** | 70.1% | **70.9%** |

### Switch alert (10% false alerts, 218 switches)

| | Matched | B2 | Trailing B2 |
| --- | --- | --- | --- |
| Alerted by the marker | 66 | 49 | 56 |
| Alerted by +0.5 s | 105 | 104 | **110** |
| Alerted by +1.5 s | 139 | 171 | **176** |
| Never alerted | 79 | 47 | **42** |
| False alerts by +0.5 s | 124 | 125 | 127 |

- Trailing B2 wins back 7 of the 17 early switch signals B2 lost against matched by the marker

### Second set of starts (5–8)

Trained 2026-11-28 (run `b2_trailing_s5-8`, same flags with `--seeds=5,6,7,8`). The past-only test passes, 199 of 199 rows and 198 of 198 pair rows. Scored by `40_evaluate_horizons.R`, which now also pairs runs against `matched_s5_8` (same starts) and `b2_trailing` (trailing start noise).

- **The gain holds up and is a little bigger.** Starts 5–8 beat B2 by 0.029 on the main curve, against 0.023 for starts 1–4, with no game worse
- **Same starts against same starts** · trailing starts 5–8 beat matched starts 5–8 by 0.032 (−0.039 to −0.025), in all 10 games
- **Trailing start noise** · starts 5–8 minus starts 1–4 is −0.006 (−0.014 to 0.002), 4 games worse. That's about the same size as the matched baseline's 0.0046, and a quarter of the gain over B2
- **It passes all five promotion conditions too**

| Score (joint log loss) | B2 (live) | Trailing, starts 1–4 | Trailing, starts 5–8 | Starts 5–8 minus B2 (interval) | Games worse |
| --- | --- | --- | --- | --- | --- |
| Main curve | 1.121 | 1.098 | **1.092** | −0.029 (−0.036 to −0.021) | 0 of 10 |
| Even −1 s to marker | 1.173 | 1.146 | **1.143** | −0.030 (−0.039 to −0.021) | 0 |
| Even −0.3 to +0.54 s | 0.820 | 0.791 | **0.780** | −0.040 (−0.047 to −0.032) | 0 |
| Old cohort, old main curve | 1.123 | 1.100 | **1.093** | −0.029 (−0.036 to −0.021) | 0 |

| Part of the read (main curve) | Starts 5–8 minus B2 (interval) | Games worse |
| --- | --- | --- |
| Ball defender (over, under, switch) | −0.019 (−0.025 to −0.014) | 0 |
| Big (show, drop, switch) | −0.017 (−0.022 to −0.010) | 0 |
| Switch or not | −0.007 (−0.010 to −0.003) | 1 |
| Brier | −0.015 (−0.018 to −0.012) | 0 |

| Check | Matched | B2 | Trailing, starts 1–4 | Trailing, starts 5–8 |
| --- | --- | --- | --- | --- |
| Main-curve difference against matched (interval) | · | −0.008 | −0.030 | **−0.037 (−0.044 to −0.028)** |
| Calibration error | 0.024 | 0.020 | 0.017 | **0.015** |
| Switches alerted by the marker (10% false alerts) | 66 | 49 | 56 | 53 |
| Switches alerted by +0.5 s | 105 | 104 | 110 | 110 |
| Switches alerted by +1.5 s | 139 | 171 | 176 | 176 |
| Top call right at −0.4 s | · | 55.2% | 56.1% | **56.8%** |
| Top call right at the marker | · | 66.9% | 68.3% | **70.0%** |

### Reading the results

- **Fresher motion is worth more than smoother motion.** A 0.08 s speed describes the player about 0.04 s ago, a 0.2 s speed about 0.1 s ago. Acceleration and turn now compare two short windows, so a plant step or a hip turn shows up sooner
- **The gain is biggest from −0.4 s to the marker**, where defenders commit to a coverage and the extra 0.06 s of freshness matters most
- **Two sets of starts agree.** Starts 1–4 gain 0.023 and starts 5–8 gain 0.029 over B2. The two sets differ by 0.006, about the size of random-start noise
- **Spacing and length tests are now open.** Speed no longer depends on the history spacing, so 0.04 s or 0.08 s spacing and shorter or longer histories can be tested against this run

### Promotion

- Owner's choice, 2026-11-28 (night). Starts 1–4 went live, the set the frozen comparison was run on
- `47_promote_trailing.R` keeps B2's folds in `02_cache/v2_pairs_2026-11-28/tf/`, writes the live folds, reruns `06_export_live.R`, `44_export_cues.R` and `45_export_scout.R`, and freezes release `live_2026-11-28_trailing`. Rerun networks match the saved probabilities to 8e-8
- `44_export_cues.R` now reads `sequences_pairs_trailing.rds`, so the card's closing speeds are over 0.08 s, the numbers the model reads
- On the 1,463 graded screens the main curve is 1.100 against B2's 1.123, better in all 10 games

## No history on trailing B2

Asked 2026-11-28 (night) and trained the same night (run `b2_trailing_nohist_s1-4`). Does the live model need each player's last 1.6 s, or is the court at the prediction frame enough? Not promoted. The live model stays live.

- **What changes** · one history step (the prediction frame) in place of nine 0.2 s steps, and two memory summaries dropped
  - Level hold · seconds each player has stayed on one side of the screener's level
  - Contact memory · the closest the handler and screener have been over the last 2 s, and how long ago
- **What stays (owner's choices)** · the now-step built exactly as live (velocity over 0.08 s, acceleration and turn against 0.16 s back, pair closing speeds over 0.08 s), time to act, the defense's earlier coverages this game, the 12 position inputs, architecture and flags, episode rows (the 7-of-9 history check stays, so every score is on the same rows), game splits, main-curve stopping and starts 1–4
- **Scripts**
  - `screen_coverage/01_scripts/03_train_transformer.R --history=none` (with the live flags). The fold file records the dropped inputs
  - `42_test_past_only_episodes.R` drops the same inputs when the run says so
  - `40_evaluate_horizons.R` adds `b2_trailing_nohist` as a candidate
  - `48_history_compare.R` (new) pairs it against live by time and over three windows. Outputs in `screen_coverage/03_outputs/experiments_history/`
- **Training** · 10 folds in parallel, 13–18 min each (live took about 29 min). Training rows identical to live (101,728 in fold 114086)
- **Past-only test passes** · 199 of 199 rows, and scrambling the prediction frame changed the pair channels on 199 of 199 rows with a pair present

### Results

Lower log loss is better. Intervals resample whole games. Live start noise (starts 5–8 minus 1–4) is −0.006 on the main curve.

- **During the decision the frame is enough.** From −1.2 s to +0.8 s no time point separates the two models. On the main curve no history is 0.005 worse, inside start noise
- **History pays at both ends.** At −2 s, where the play is still forming, no history is 0.024 worse in 9 of 10 games. After the screen it can't remember how the defenders came through it, and at +1.2 s and +1.52 s it is about 0.06 worse in 9 of 10 games
- **Everything else is level.** It still passes all five promotion conditions against matched (−0.025). Calibration error 0.017 for both. Switch alerts at 10% false alerts · 57 by the marker (live 56), 113 by +0.5 s (110), 175 by +1.5 s (176)

| Window (joint log loss) | Live | No history | Difference (interval) | Games worse |
| --- | --- | --- | --- | --- |
| Main curve | 1.098 | 1.103 | +0.005 (−0.004 to +0.016) | 6 of 10 |
| Early, −2 s to −1 s | 1.406 | 1.417 | +0.011 (+0.002 to +0.019) | 7 |
| After, +0.52 s to +1.5 s | 0.647 | 0.678 | **+0.031 (+0.009 to +0.055)** | 8 |
| Even −1 s to marker | 1.146 | 1.151 | +0.005 (−0.006 to +0.016) | 6 |
| Even −0.3 to +0.54 s | 0.791 | 0.798 | +0.007 (−0.004 to +0.020) | 5 |

| Part of the read | Main curve | After +0.52 s |
| --- | --- | --- |
| Ball defender (over, under, switch) | +0.002 (−0.005 to +0.010) | +0.020 (+0.006 to +0.036) |
| Big (show, drop, switch) | +0.005 (−0.002 to +0.011) | +0.017 (+0.003 to +0.032) |

### By time from the marker

| Time | Screens | Live | No history | Difference (interval) | Games worse |
| --- | --- | --- | --- | --- | --- |
| −2.0 s | 1,438 | 1.444 | 1.467 | +0.024 (+0.015 to +0.033) | 9 |
| −1.6 s | 1,456 | 1.430 | 1.443 | +0.013 (+0.004 to +0.022) | 7 |
| −1.2 s | 1,464 | 1.376 | 1.378 | +0.002 (−0.012 to +0.015) | 5 |
| −0.8 s | 1,473 | 1.301 | 1.297 | −0.004 (−0.014 to +0.006) | 5 |
| −0.4 s | 1,483 | 1.104 | 1.111 | +0.006 (−0.005 to +0.019) | 5 |
| Marker | 1,490 | 0.828 | 0.837 | +0.009 (−0.003 to +0.022) | 7 |
| +0.4 s | 1,449 | 0.671 | 0.677 | +0.006 (−0.010 to +0.023) | 4 |
| +0.8 s | 1,328 | 0.610 | 0.624 | +0.014 (−0.007 to +0.038) | 4 |
| +1.2 s | 1,142 | 0.670 | 0.728 | **+0.058 (+0.026 to +0.094)** | 9 |
| +1.52 s | 1,008 | 0.826 | 0.892 | **+0.066 (+0.033 to +0.095)** | 9 |

### Reading the results

- **The decision is read from the court picture.** Where each defender stands against the screener and handler, plus how fast he is moving right now, carries almost all of the read from −1.2 s to +0.8 s. This matches the 1st-place BDB 2026 model, whose time encoder leans on the latest frame
- **The history works as memory.** Two seconds out, the last 1.6 s shows how the action is forming. After the screen, it holds where the defenders were when the handler came off. A frame at +1.2 s can look like a drop even when the big showed and recovered
- **Steps and memory summaries are not split.** Both were removed together, so the after-screen loss could come from either. A run with no steps and the memory kept would split them
- **A single-frame read is now an option for a whiteboard tool.** From about −1.2 s to +0.8 s a coach could move a defender and see the forecast change without making up his last 1.6 s
- **For the spacing and length tests.** The history earns its place at the edges of the window. A shorter history (0.8 s) would likely keep the decision-window read and lose the after-screen memory, so those runs should be scored on the after window too

## History spacing and length on trailing B2

Set up 2026-11-28 (night) and trained overnight (finished 2026-11-29 about 04:30). None of the six replaces live. The owner asked whether 9 moments 0.2 s apart (1.6 s) was ever tested. It wasn't. Now that speeds are measured over their own short spans (trailing motion), the spacing between moments and the length of the history can change without changing any input. The no-history run above says where to look · the frame alone matches live from −1.2 s to +0.8 s, and history pays at −2 s and after +1 s.

- **Scripts**
  - `03_train_transformer.R --spacing=<frames> --moments=<n>` (trailing B2 only). The fold file records spacing, moments, reach and the cache it read
  - `49_wide_history_cache.R` (new) · builds `02_cache/episodes_v2/sequences_pairs_trailing_wide.rds` with frames stored from −4.4 s (the trailing cache starts at −3.6 s), so a 2.4 s history fits from the earliest row. Checks in `screen_coverage/03_outputs/experiments_spacing/wide_cache_checks.csv`
  - `42_test_past_only_episodes.R` reads the run's spacing and cache
- **Held equal** · every input and its formula, the now step (identical to live in every setting), episode rows, architecture and flags, game splits, main-curve stopping and starts 1–4

### The grid

| Run | Spacing | Moments (with now) | History | What it tests | Time per fold |
| --- | --- | --- | --- | --- | --- |
| live `b2_trailing_s1-4` | 0.2 s | 9 | 1.6 s | reference | 29 min |
| `sp2_m21` | 0.08 s | 21 | 1.6 s | finer spacing, same length | about 45 min |
| `sp1_m41` | 0.04 s | 41 | 1.6 s | every frame, same length | about 80 min |
| `sp5_m5` | 0.2 s | 5 | 0.8 s | shorter, same spacing | about 25 min |
| `sp2_m11` | 0.08 s | 11 | 0.8 s | finer and shorter (owner's 10 moments at 0.08 s) | about 30 min |
| `sp1_m5` | 0.04 s | 5 | 0.16 s | owner's 5 most recent frames | about 25 min |
| `sp5_m13` | 0.2 s | 13 | 2.4 s | longer, same spacing (wide cache) | about 35 min |

- Spacing at a fixed 1.6 s · live, `sp2_m21`, `sp1_m41`. At 0.8 s · `sp5_m5`, `sp2_m11`
- Length at 0.2 s spacing · `sp5_m5` (0.8 s), live (1.6 s), `sp5_m13` (2.4 s). At 0.08 s · `sp2_m11` against `sp2_m21`
- `sp1_m5` sits between no history and live
- Times are from 3-epoch smoke runs of each setting on fold 114243 (per epoch · live 10 s, 41 moments 27 s, 21 moments 16 s, 13 moments 12 s, 11 moments 11 s, 5 moments 8 s), scaled by live's 29 min fold. About 40 fold-hours in all, about 4 hours at 12 folds at a time

### Checks before training

- Every setting fits from the earliest row (−2 s), and its histories match the stored values at now, now − spacing, … on 500 sampled rows, with the same mirroring. Its now step is live's own
- The wide cache equals the trailing cache on the trailing cache's frames for every input but level hold, and level hold from −2 s on. Values at a frame ignore every later frame
- **Level hold before −2 s.** The trailing cache starts counting level hold at 0 at −3.6 s, so on the oldest history steps of the earliest rows live reads a hold that is too short (about 505,000 player-frames between −3.6 s and −2 s differ from the wide cache). Only the 2.4 s run reads the wide cache, so if it wins, a control (live spacing and length on the wide cache) would separate the longer history from the corrected hold
- **Past-only control fixed.** `42_test_past_only_episodes.R` checked that scrambling the prediction frame changes the defenders' pair channels on the oldest history step, not the current one. It now checks step 1. Rerun on live · passes, 199 of 199 rows with a pair present (198 of 198 before)

### How it will be judged

Set before training. Lower log loss is better, intervals resample whole games, live start noise is 0.006 on the main curve.

- Main curve, the two secondary scores, the early (−2 s to −1 s) and after (+0.52 s to +1.5 s) windows, and every 0.4 s from −2 s to +1.52 s, each run paired against live (a general version of `48_history_compare.R`)
- A setting replaces 9 × 0.2 s only if it beats live on the main curve by more than start noise with an interval below 0, is not worse on the after window, and passes the five frozen promotion conditions against matched
- Past-only test on any setting put forward

### Training

- One queue, folds started only while 10 GB of memory was free (`scratchpad` queue script, 2 min apart). The 41-moment folds use about 8 GB each against 3 GB for live, so the grid ran 7 to 12 folds at once and took about 5 hours (23:20 to 04:30)
- `40_evaluate_horizons.R` lists the six runs (`sp<k>_m<n>`) and checks the five conditions. `50_spacing_compare.R` (new) pairs each against live. Outputs in `screen_coverage/03_outputs/experiments_spacing/` (`windows.csv`, `by_time.csv`, `verdict.csv`)

### Results

Lower log loss is better, difference is run minus live, intervals resample whole games. Live start noise (starts 5–8 minus 1–4) is −0.006 on the main curve, −0.011 on the −0.3 to +0.54 s stretch.

| Run | Spacing | History | Main curve (interval) | −1 s to marker | −0.3 to +0.54 s | Early −2 to −1 s | After +0.52 to +1.5 s (interval) |
| --- | --- | --- | --- | --- | --- | --- | --- |
| live | 0.2 s | 1.6 s | 1.098 | 1.146 | 0.791 | 1.406 | 0.647 |
| `sp1_m41` | 0.04 s | 1.6 s | +0.009 (+0.003 to +0.015) | +0.008 | +0.013 | +0.005 | +0.016 (−0.000 to +0.031) |
| `sp2_m21` | 0.08 s | 1.6 s | +0.001 (−0.007 to +0.010) | +0.003 | −0.001 | −0.001 | +0.005 (−0.017 to +0.025) |
| `sp5_m13` | 0.2 s | 2.4 s | +0.010 (+0.003 to +0.016) | +0.008 | +0.019 | +0.006 | +0.038 (+0.012 to +0.064) |
| `sp5_m5` | 0.2 s | 0.8 s | −0.006 (−0.014 to +0.004) | −0.005 | −0.013 | +0.013 | −0.006 (−0.023 to +0.012) |
| `sp2_m11` | 0.08 s | 0.8 s | +0.001 (−0.008 to +0.010) | +0.001 | +0.001 | +0.008 | +0.025 (+0.001 to +0.050) |
| `sp1_m5` | 0.04 s | 0.16 s | −0.000 (−0.010 to +0.010) | −0.001 | −0.002 | +0.012 | +0.021 (+0.005 to +0.039) |
| no history | – | 0 | +0.005 (−0.004 to +0.016) | +0.005 | +0.007 | +0.011 | +0.031 (+0.009 to +0.055) |

| Run | −2 s | −0.8 s | Marker | +0.8 s | +1.2 s | +1.52 s |
| --- | --- | --- | --- | --- | --- | --- |
| `sp1_m41` | +0.007 | +0.004 | +0.012 | **+0.021** | +0.020 | +0.008 |
| `sp2_m21` | −0.002 | +0.001 | −0.002 | +0.009 | +0.011 | +0.006 |
| `sp5_m13` | +0.012 | +0.002 | +0.015 | **+0.042** | **+0.050** | **+0.041** |
| `sp5_m5` | **+0.030** | −0.005 | −0.013 | −0.014 | +0.002 | +0.021 |
| `sp2_m11` | +0.018 | +0.000 | −0.001 | +0.021 | **+0.044** | **+0.043** |
| `sp1_m5` | **+0.029** | −0.004 | −0.003 | +0.005 | **+0.041** | **+0.060** |

Bold · interval above 0.

- **None replaces live.** The rule needed the main curve better by more than start noise with an interval below 0, and the after window not worse. No run passes the first part. All six still pass the five conditions against matched
- **Closest · `sp5_m5`** (5 moments 0.2 s apart, 0.8 s). −0.006 on the main curve and −0.013 on the review stretch, the same size as live's own start noise (−0.006 and −0.011). It loses at −2 s (+0.030, 9 of 10 games), where a 0.8 s history can't see the play forming
- **Finer spacing never helped.** At 1.6 s · 0.2 s ≈ 0.08 s, and every frame (0.04 s) is worse at the marker and after it. At 0.8 s · 0.08 s loses the after-screen memory (+0.025) that 0.2 s keeps (−0.006)
- **Longer is worse.** 2.4 s loses everywhere and most after the screen (+0.04 at +0.8 to +1.5 s). It also read the corrected level hold (see Checks), but with no gain to explain, no control run is needed
- **Very short histories behave like no history** · level during the decision, worse at −2 s and after +1.2 s

### Reading the results

- **About 1 to 1.6 s at 0.2 s apart is the right shape for this much data.** More moments (finer or longer) give the time attention more to sort through with about 1,200 training screens per fold, and it does worse, most clearly after the screen. Fewer, wider-spaced moments do as well or better
- **What the history is for.** The court at the frame plus current speeds carries the decision. The history adds where the play came from (early) and how the defenders came through the screen (after). 0.2 s steps cover both well enough. Frame-by-frame detail adds noise, not signal
- **Live stays live.** Nothing here beats 9 × 0.2 s by more than random starts do
- **If tested further** · coarser spacing is the only direction left untried (for example 5 moments 0.4 s apart over 1.6 s), since every comparison here favoured 0.2 s over finer spacing. Past-only tests were not rerun, since no setting was put forward

## Which inputs live trailing B2 leans on

How much the fitted live model uses each input, measured without retraining (owner's question, 2026-11-29). `51_input_importance.R` reruns each held-out game's four live networks on that game's eligible episode rows with one input changed and compares the joint log loss with the unchanged rerun (largest rerun difference 9e-8 on every game).

- **Scramble** · the input is shuffled across the game's rows, all 10 players and 9 moments of a row together, 3 shuffles averaged. Missing players keep 0
- **Zero** · the input set to 0, the value the model sees for a missing player
- **Swap** · a rate input replaced by the same rate worked out from the history the model already sees, one moment (0.2 s) apart. The oldest moment keeps its value
- Scored like the spacing grid · each screen once per window, game-resampled intervals. An input matters if the rise beats live start noise (0.006) with the interval above 0
- It measures use by this fitted model. A model retrained without an input can pick up the signal from an overlapping input, so only a retrain shows what dropping one costs

### Main curve

| Input | Scramble rise (interval) | Zero rise | Swap rise |
|---|---|---|---|
| All motion (velocity, speed, accel, turn, level speed) | +0.284 (+0.246 to +0.326) | | |
| All pair relationships | +0.253 (+0.241 to +0.267) | | |
| Velocity | +0.142 | +0.058 | |
| Speed + accel | +0.065 | +0.090 | |
| Level | +0.057 | | |
| Speed | +0.048 | +0.077 | |
| Level speed | +0.047 | +0.024 | +0.0035 |
| Handler–defender distance | +0.044 | | |
| Defenses so far | +0.024 (+0.007 to +0.044) | | |
| Acceleration | +0.020 (+0.017 to +0.024) | +0.014 | **+0.0004** (+0.0002 to +0.0007) |
| Position groups | +0.022 | | |
| Time to act | +0.013 | | |
| Closing speed to handler / screener | +0.012 / +0.024 | +0.009 / +0.011 | +0.0016 / +0.0009 |
| Court position (x, y) | +0.006 | | |
| Level hold | +0.006 | | |
| Closeness | +0.005 | | |
| Offset from the handler | +0.003 | | |
| Turn | +0.0015 (+0.000 to +0.003) | +0.002 | +0.0006 |

Full table with every window in `screen_coverage/03_outputs/input_importance/importance.csv`.

### Reading the results

- **Acceleration is read and redundant.** Scrambling it costs +0.020, so the model uses it. Replacing it with the speed change between neighbouring moments costs +0.0004 (+0.0002 to +0.0007). The swapped value correlates 0.98 with the stored one. Everything acceleration tells the model is already in the speed history
- **After the screen, zeroing acceleration helps** · −0.004 (−0.007 to −0.001), 8 of 10 games better. Scrambling costs only +0.004 there
- **Turn is barely used** · scrambled +0.0015, under start noise in every window
- **The other rates are also covered by the history** · every swap rises less than 0.004 (level speed the largest)
- **Weakest inputs** · turn, offset from the handler, closeness, level hold and court position, each under start noise or barely above
- **Motion and pair relationships carry the model** · scrambling either group costs over 0.25
- **Next test if wanted** · one retrain of trailing B2 without acceleration and turn (10 folds × starts 1–4) settles whether dropping them costs anything

## Trailing B2 without acceleration and turn

The owner said retrain without the two inputs the importance check found covered by the history (2026-11-29).

- **One change against live** · acceleration and turn left out of every player's 9 history moments, 28 player inputs in place of 30. Rows, splits, flags, architecture and starts 1–4 unchanged
- `03_train_transformer.R --fold=<game> --data=episodes_v2 --personnel --positions=hard --pos-into=switch --memory=no --seeds=1,2,3,4 --pairs --motion=trailing --drop=accel,turn`, run `b2_trailing_noaccelturn_s1-4`

### How it will be judged

Set before training. The question is whether the simpler model gives up anything, so the rule asks it to match live.

- **Matches live** · main curve minus live under start noise (+0.006), and the −2 s to −1 s and after-screen windows each under start noise too
- **Better than live** · beats live on the main curve by more than start noise with the interval below 0, not worse after the screen
- Either way it must pass the five frozen conditions against matched and the past-only test before the owner decides on promotion
- Worse than start noise in any of the three windows means acceleration or turn carried something the history does not

### Training

- 10 folds × starts 1–4, 11:12 to 11:44 on 2026-11-29, all 10 at once (about 3 GB each)
- Scored with `40_evaluate_horizons.R` (`noaccelturn`) and `50_spacing_compare.R` (`drop_verdict.csv`)

### Results

Run minus live, joint log loss, game-resampled intervals.

| Window | Run | Live | Run minus live (interval) | Games worse |
|---|---|---|---|---|
| Main curve | 1.109 | 1.098 | **+0.011** (+0.003 to +0.020) | 7 of 10 |
| −1 s to the marker | 1.160 | 1.146 | +0.013 (+0.004 to +0.024) | 7 |
| −2 s to −1 s | 1.411 | 1.406 | +0.005 (−0.005 to +0.014) | 8 |
| After the screen | 0.655 | 0.647 | +0.007 (−0.015 to +0.034) | 4 |

- **By defender (main curve)** · screener's defender +0.009 (+0.004 to +0.015), ball handler's defender +0.004 (−0.004 to +0.012)
- **By time** · worst just before the marker, +0.018 at −0.4 s (+0.007 to +0.031). Level with live at +0.4 s
- **Against matched** · still better by 0.020 and passes all five frozen conditions. The loss is against trailing B2 only
- **Verdict by the rule set before training** · does not match live (main curve and after-screen window above start noise). Not put forward

### Reading the results

- **The information is in the history, but the model learns it more easily from the ready-made rate.** The swap test showed the speed history carries what acceleration says. A model trained without acceleration still has to work out the speed change across moments itself, and with about 1,200 training screens per fold it does that less well
- **The loss sits where acceleration mattered most** · just before the screen, and mostly for the screener's defender, the one deciding between showing and dropping
- **Turn is not separated from acceleration here.** Turn alone was barely used in the importance check, so most of the loss is likely acceleration
- **Lesson for the importance check** · a swap rise near 0 says the information is redundant, not that the model can do without the ready-made input. The retrain is what decides

## Trailing B2 without turn

The owner said try dropping turn alone after the run without acceleration and turn lost (2026-11-29). Turn was barely used in the importance check (+0.0015 when scrambled).

- **One change against live** · turn left out of every history moment, 29 player inputs in place of 30. Everything else unchanged
- `03_train_transformer.R ... --pairs --motion=trailing --drop=turn`, run `b2_trailing_noturn_s1-4`
- **Judged by the same rule, set before training** · matches live if the main curve, −2 s to −1 s and after-screen windows each sit under start noise (0.006). Better than live if it beats live on the main curve by more than start noise with the interval below 0 and is not worse after the screen

### Results

10 folds × starts 1–4, 11:52 to 12:24 on 2026-11-29. Run minus live, joint log loss.

| Window | Run | Live | Run minus live (interval) | Games worse |
|---|---|---|---|---|
| Main curve | 1.097 | 1.098 | **−0.001** (−0.009 to +0.007) | 3 of 10 |
| −1 s to the marker | 1.146 | 1.146 | −0.000 (−0.009 to +0.010) | 4 |
| −2 s to −1 s | 1.401 | 1.406 | −0.005 (−0.016 to +0.006) | 5 |
| After the screen | 0.647 | 0.647 | +0.000 (−0.016 to +0.019) | 5 |

- **By defender (main curve)** · ball handler's defender −0.002, screener's defender +0.000
- **By time** · within ±0.008 of live from −2 s to +0.8 s. +0.014 at +1.2 s (−0.008 to +0.037), inside its interval
- **Against matched** · better by 0.032 (0.024 to 0.039), passes all five frozen conditions
- **Verdict by the rule set before training** · matches live. Not better than live

### Reading the results

- **Turn can go at no cost.** The model without it scores the same as live in every window, so live's turn input adds nothing the velocity history does not already give
- **Acceleration is what the earlier run lost.** Without acceleration and turn the main curve was +0.011 worse, without turn alone −0.001
- **Promotion is the owner's call** · same accuracy with one input fewer. It would need the past-only test on these networks, a promotion script like `47_promote_trailing.R`, and the Example Play and feature list updated to 15 measures

### Promotion

- The owner made it live on 2026-11-29 (`52_promote_noturn.R`, release `live_2026-11-29_noturn`). Past-only test 199 of 199
- On the 1,463 graded screens · main curve 1.098 against 1.100, 0.002 better (−0.007 to +0.010)

## Both sides of the floor, and no level hold

The owner asked for this on 2026-11-29 after two plays showed reads jumping with nothing new on the floor (pick-184439-4-161 at +1.00 s and the Example Play at +0.64 s).

- **The mirror jump** · every history is mirrored so the screener is on the y ≥ 0 side at the prediction frame. When the screener crosses the middle of the floor, every left/right input flips in one frame. On live, those 798 frames move a defender's read 7–9 points on average against 1.3–1.5 on other frames
- **The level-hold jump** · level hold falls from up to 1.6 s to 0 when a defender's level against the screener enters the ±0.5 ft band. Those 2,214 frames move a read about 4 points on average, and after the screen the level is measured against the rolling screener
- **mirror** · live (trailing B2 without turn) trained with half the rows flipped to the other side at random, and every prediction averaging both sides. `03_train_transformer.R ... --drop=turn --mirror=both`, run `b2_trailing_noturn_mirror_s1-4`
- **mirror_nohold** · the same without the level-hold input. `--drop=turn,lvl_hold --mirror=both`, run `b2_trailing_noturn_nohold_mirror_s1-4`
- Scored by `53_mirror_hold_compare.R` → `screen_coverage/03_outputs/experiments_mirror/`

### How it will be judged

Set before any result was seen.

- **A run can replace live** if its main curve, −2 s to −1 s and after-screen windows are each no worse than live by more than start noise (0.006, trailing B2 starts 5–8 against 1–4), and its mean read change on screener-crossing frames is at most half of live's for both defenders
- **mirror_nohold against mirror** · the same score rule, with hold-reset frames in place of crossing frames
- **Also reported, not judged** · how often each defender's top coverage changes per screen, before and after +0.5 s, and the two plays frame by frame

### Results

10 folds × starts 1–4 for each run, 20 processes at once, 16:31 to about 17:30 on 2026-11-29 (about 7 GB each, so the machine paged). Run minus reference, joint log loss, interval from resampling whole games.

| Window | mirror − live | mirror_nohold − live | mirror_nohold − mirror |
|---|---|---|---|
| Main curve | +0.008 (−0.001 to +0.018) | +0.006 (+0.000 to +0.013) | −0.002 (−0.012 to +0.009) |
| −1 s to the marker | +0.007 | +0.004 | −0.004 |
| −0.3 to +0.54 s | +0.020 | +0.007 | −0.013 |
| −2 s to −1 s | −0.006 | **+0.019** (+0.004 to +0.038) | **+0.026** (+0.015 to +0.037) |
| After the screen | **+0.031** (+0.000 to +0.072) | +0.006 | −0.024 (−0.061 to +0.007) |

Mean one-frame change in a defender's read (points), consecutive eligible frames.

| Frame kind | Frames | Live guard / big | mirror | mirror_nohold |
|---|---|---|---|---|
| Screener crosses the middle | 798 | 7.4 / 9.0 | **1.2 / 1.6** | 1.2 / 1.7 |
| Level hold resets | 2,214 | 4.0 / 3.8 | 4.1 / 3.7 | **1.9 / 1.8** |
| Every other frame | 120,156 | 1.3 / 1.5 | 1.2 / 1.5 | 1.3 / 1.6 |

- **One-frame jumps over 15 points on crossing frames** · live 99 guard and 152 big, mirror 2 and 2
- **Top-coverage changes per screen** · down slightly in both runs (big, to +0.48 s · live 1.45, mirror 1.37, mirror_nohold 1.40)
- **Verdict by the rule set before training** · neither replaces live. mirror is steadier but worse on the main curve (+0.008 against noise 0.006) and after the screen (+0.031). mirror_nohold is steadier but worse from −2 s to −1 s (+0.019)

### Reading the results

- **The mirror jump is gone.** Crossing frames now move a read about as much as any other frame
- **The side of the floor is real information, and averaging both sides throws it away.** The recorded coverages differ by the screener's side at the screen (over + drop 36% on one side, 30% on the other, chi-square p = 0.03). mirror loses 0.011 on screens where the screener never crosses from −1 s on, and only 0.002 on the 461 that do
- **Level hold carries early information.** Without it the read is worse from −2 s to −1 s (+0.033 at −2 s against mirror), better after the screen (−0.024), and hold-reset jumps halve
- **What a fix needs** · a side-of-floor input that changes smoothly through the middle (the screener's own unmirrored y is 0 there), and a level memory that does not reset on a 0.06 ft move

## No mirror, and a level memory that needs a clear move

The owner chose these on 2026-11-29 after the both-sides and no-hold runs.

- **raw** · live (trailing B2 without turn) with no mirroring at all. The court stays turned for the attack (hoop at +x, by rotation, so y keeps the offense's left and right). Nothing flips when the screener crosses the middle, and the side of the floor stays in the inputs. `03_train_transformer.R ... --drop=turn --mirror=none`, run `b2_trailing_noturn_raw_s1-4`
- **lvlmem** · live with level hold replaced by a level memory built by `54_level_memory.R`. One change against live, mirroring as live

### How the level memory is set

Written before any number was looked at. Everything is set separately for each fold from its nine other games, never the held-out game.

- **The line** · for the screener's defender, the level at the pick frame where show and drop are equally likely (logistic fit of show against level, switches left out). For the handler's defender, the same for over against under. Every other player keeps the screener's level as the line
- **The band** · a defender changes side only when his level clears the line by the band. Candidate bands 0.5, 1, 1.5, 2 and 3 ft. The chosen band is the narrowest where under 10% of side changes reverse within 0.4 s, counted on that defender's frames from −3.6 s to +2 s. Chosen separately for the two defenders. Other players use the handler's defender's band
- **The input** · seconds on the current side (capped at 1.6 s, as now), + above the line and − below, 0 until the player first clears the band or while he is untracked
- **Judged by the same rule** as the both-sides runs · main curve, −2 s to −1 s and after the screen each no worse than live by more than start noise (0.006), and the mean read change on hold-reset frames at most half of live's

raw is judged the same way, with screener-crossing frames in place of hold-reset frames.

### Results

raw · 10 folds × starts 1–4, 17:55 to about 18:25 on 2026-11-29. lvlmem · 18:27 to about 19:00. `54_level_memory.R` chose a line of −0.40 to −0.57 ft for the handler's defender and −3.64 to −3.88 ft for the screener's defender across the folds, and the 0.5 ft band in every fold. Quick reversals were already rare at 0.5 ft (0.13% guard, 0.09% big), because a player now has to clear the band to change side, not just enter it.

Run minus live, joint log loss.

| Window | raw − live | lvlmem − live |
|---|---|---|
| Main curve | **+0.016** (+0.005 to +0.027) | +0.007 (−0.002 to +0.016) |
| −1 s to the marker | +0.014 | +0.007 |
| −0.3 to +0.54 s | +0.029 | +0.010 |
| −2 s to −1 s | +0.004 | +0.009 (−0.003 to +0.023) |
| After the screen | **+0.035** (+0.010 to +0.062) | +0.007 (−0.012 to +0.028) |

Mean one-frame change in a defender's read (guard / big, points).

| Frame kind | Live | raw | lvlmem |
|---|---|---|---|
| Screener crosses the middle | 7.4 / 9.0 | **1.3 / 1.6** | 7.0 / 8.3 |
| Level hold resets | 4.0 / 3.8 | 4.1 / 3.8 | **1.7 / 1.7** |
| Every other frame | 1.3 / 1.5 | 1.3 / 1.5 | 1.3 / 1.5 |

- **One-frame jumps over 15 points on other frames, lvlmem** · 230 guard and 183 big, against live's 89 and 132. The new memory jumps when a defender really clears the band (from ±1.6 s to 0 and the sign flips), so some jumps moved rather than vanished
- **The two plays** · raw holds the Example Play's guard at under through +0.64 s (under 62%) and keeps Tavares's show jump at +1.00 s (14% → 57%, the hold reset). lvlmem removes Tavares's jump (18% → 21%) but keeps the Example Play's flip to over at +0.64 s (21% → 55%, the mirror)
- **Verdict by the rule set before training** · neither replaces live. raw is clearly worse. lvlmem is 0.007 to 0.009 worse in each window, just past start noise (0.006), with every interval including 0

### Reading the results

- **Every fix so far costs about the same small amount.** Both sides +0.008, both sides without hold +0.006, raw +0.016, level memory +0.007, all on the main curve
- **The one mirrored orientation helps learning more than the side of the floor does.** raw keeps the side but has to learn both orientations from about 1,200 training screens, and loses twice what averaging both sides loses. So the both-sides loss is mostly the extra orientation to learn, not mainly the lost side information as first read
- **Live has a small head start in every comparison.** It was picked as the best of several runs on these same scores, so a fresh run of the same quality would be expected to land a little behind it. This does not change any verdict but makes the 0.006–0.009 gaps less telling
- **A fix that needs no retrain** · blend live's two orientations by how far the screener is from the middle (all of one side far from the middle, half and half at the middle). Live's reads stay as they are away from the middle, and nothing jumps at the crossing. Not yet tried

## Blending live's two orientations near the middle

The owner said try it on 2026-11-29 (night). No retraining. The live networks are rerun on every eligible row twice, once with the court as turned for the attack and once mirrored, and the two forecasts are blended by the screener's own y at the prediction frame.

- **Weight on the as-turned forecast** · 0.5 + y / (2τ), held between 0 and 1. So beyond τ feet from the middle the read is exactly live's, and at the middle it is half and half. Nothing changes in one frame when the screener crosses
- **Candidates** · τ = 1, 2, 3, 4 and 6 ft
- `55_orientation_blend.R --game=<id>` (rerun, checked against live's saved forecasts), then `--summarise` → `screen_coverage/03_outputs/orientation_blend/`

### How it will be judged

Written before any result was seen.

- **The chosen width** is the smallest τ whose mean read change on screener-crossing frames is at most twice that on other frames, for both defenders
- **It can replace live** if its main curve, −2 s to −1 s and after-screen windows are each no worse than live by more than start noise (0.006)
- All five widths are reported

### Results

Rerunning live's networks reproduces its saved forecasts on all ten games (largest difference 9e-8). The screener is within 1 ft of the middle on 8.5% of eligible frames, within 2 ft on 17%, within 6 ft on 51%.

Blend minus live, joint log loss, interval from resampling whole games.

| τ | Main curve | −2 s to −1 s | After the screen | Crossing-frame change, guard / big (points) |
|---|---|---|---|---|
| Live | — | — | — | 7.4 / 9.0 |
| 1 ft | −0.0009 (−0.0015 to −0.0004) | −0.0009 | −0.0007 | 1.6 / 2.1 |
| 2 ft | −0.0012 (−0.0022 to −0.0004) | −0.0015 | −0.0009 | 1.3 / 1.8 |
| 3 ft | −0.0011 (−0.0026 to +0.0002) | −0.0019 | −0.0007 | 1.3 / 1.7 |
| 4 ft | −0.0009 | −0.0024 | −0.0004 | 1.2 / 1.6 |
| 6 ft | −0.0005 | −0.0031 | +0.0002 | 1.2 / 1.6 |

- **Other frames move 1.3 / 1.6 points under every width**, the same as live
- **Jumps over 15 points on crossing frames** · live 99 guard and 152 big, every blend 1–2 and 2
- **Verdict by the rule set before running** · τ = 1 ft is the smallest steady width (crossing frames 1.6 / 2.1 points against 1.3 / 1.6 on other frames). Its windows are all slightly better than live, so it can replace live. 2 ft is a touch steadier and better again, but the rule picks 1 ft
- **The two plays** · Tavares's screen has no crossing near +1 s, so it is unchanged (the level-hold jump stays). In the Example Play the guard's read moves to over across 0.4 s (under 59% at +0.44 s, over 52% at +0.60 s, 70% by +0.80 s) instead of in one frame. It ends where live ends

### Reading the results

- **The jump was the mirror rule, and the blend removes it at no cost.** The forecasts away from the middle are untouched, and near the middle the average of both orientations scores slightly better than either alone
- **The late over read in the Example Play is not only the mirror.** Once Fall is clearly on the other side, live's networks read over in either case. The mirror made it arrive in one frame. The both-sides and no-mirror retrains read under there, so how the networks treat that side is the open question, not the jump
- **Nothing to retrain** · putting it live means rerunning live's networks in both orientations in the exports (`06_export_live.R`, `44`, `45`, `25`), not new networks

### Promotion

- The owner put the 1 ft blend live on 2026-11-29 (late night). `56_promote_blend.R` keeps the outgoing folds in `02_cache/v2_noturn_2026-11-29/tf/` (`SEQ_NOTURN_DIR`), checks that picking the mirror rule's side reproduces every saved forecast (episode, validation, heads, attention), writes the blended forecasts into `02_cache/tf/`, reruns 06, 44 and 45, and freezes release `live_2026-11-29_blend` (64 files, the rerun from the release copies matches exactly). The networks are the same files
- On the 1,463 graded screens · main curve 1.098, 0.0009 better (0.0004 to 0.0015), 9 of 10 games. Before the screen 1.274 (was 1.275), after 0.661 (was 0.662). 0.095 better than the logistic baseline. Top coverage right at −0.4 s 55.6%, at the pick frame 68.8%

## Screen-set inputs measured from where the screen was set

The owner chose this on 2026-11-30, taking SkillCorner's pick frame as the ground truth for when the screen happened. Aimed at the level-hold jump (Tavares at +1.00 s on pick-184439-4-161, where Shermadini's roll pulled Tavares's level against him into the ±0.5 ft band) and at reads after the screen that follow where the rolling screener went.

- **One run against live (trailing B2 without turn), all changes together** · `57_screen_spot_cache.R` adds 15 channels to every player's history and freezes level hold at its pick-frame value. `03_train_transformer.R ... --drop=turn --spot`, run `b2_trailing_noturn_spot_s1-4`
  - screen_set · 1 from the pick frame on
  - Level, level speed and position measured from the screen spot (the screener at the pick frame) after the screen, from the screener before it. The two agree at the pick frame
  - Highest and lowest level since the pick frame, so a show big who retreats with the drive keeps the height he reached at the screen
  - Depth against the handler, every frame
  - The screen defenders' pair channels to the spot (gap, distance, relative velocity, closing speed)
- **What the model now knows** · still never told when the screen will come. From the pick frame on, it is told the screen has come, at SkillCorner's frame
- **Compared unblended against live's unblended folds** (`b2_trailing_noturn_s1-4`), so the orientation blend does not enter either side. A run that passes would be blended the same way before going live

### How it will be judged

Written before training.

- **It can replace live** if its main curve, −2 s to −1 s and after-screen windows are each no worse than live by more than start noise (0.006), and its mean read change on live's level-hold reset frames is at most half of live's for both defenders
- **Also reported** · every window, by time, the two plays frame by frame, and read changes on other frames

### Results

10 folds × starts 1–4, 2026-11-30, about 30 minutes. Run minus live (both unblended), joint log loss, interval from resampling whole games.

| Window | Run | Live | Run minus live | Games worse |
|---|---|---|---|---|
| Main curve | 1.073 | 1.097 | **−0.023** (−0.034 to −0.013) | 1 of 10 |
| −1 s to the marker | 1.133 | 1.146 | −0.014 (−0.026 to −0.001) | 2 |
| −0.3 to +0.54 s | 0.764 | 0.789 | −0.026 (−0.035 to −0.015) | 0 |
| −2 s to −1 s | 1.366 | 1.401 | **−0.036** (−0.051 to −0.021) | 1 |
| After the screen | 0.547 | 0.647 | **−0.101** (−0.117 to −0.081) | 0 |

- **By defender (main curve)** · ball handler's defender −0.016, screener's defender −0.010
- **By time** · better at every time checked, −0.028 at −2 s, −0.012 at −0.4 s, −0.020 at the pick frame, −0.053 at +0.4 s, −0.14 at +1.2 s, −0.19 at +1.52 s
- **Before the screen only one input is new** · depth against the handler. Every other new channel equals its screener-relative twin there and screen_set is 0, so the early gain comes from depth against the handler
- **Level-hold reset frames** · mean read change 4.0 / 3.8 → 2.5 / 2.2 points (guard / big), down 37% and 41%. Jumps over 15 points there 55 / 81 → 44 / 16
- **A new jump at the pick frame** · on that one frame the read moves a median 10 points (guard) and 11 points (big), against 1 point for live. 428 guard and 479 big jumps over 15 points out of 1,490 screens. Every other stretch has fewer or similar large jumps than live (after +0.52 s · 70 / 41 against 68 / 113)
- **Top-coverage changes per screen after +0.52 s** · guard 0.30 → 0.23, big 0.34 → 0.28
- **The two plays** · Tavares's show read no longer jumps at +1.00 s (37% → 39%, live 15% → 62%), and his show read climbs steadily to 45% by +1.2 s. The Example Play's guard stays under through +1.0 s (76%, recorded under + drop) instead of flipping to over. The unblended mirror jump at +0.64 s is still there (over 7% → 32%), which the orientation blend removes
- **Verdict by the rule set before training** · the scores pass easily, but hold-reset frames fall 37–41%, short of the half the rule asked for. So by the rule it cannot replace live. The owner decides

### Reading the results

- **The largest gain of any change so far.** Main curve −0.023 against start noise of 0.006, better in 9 of 10 games, and −0.10 after the screen
- **Reads after the screen now hold the coverage instead of following the roll.** Highest level since the screen and the spot reference keep the show/drop decision made at the screen, and the guard's under no longer flips once the play moves
- **The model leans on knowing the screen has happened.** The read sharpens in one frame at SkillCorner's pick frame, and that move is toward the recorded coverage on average (−0.020 at the pick frame). It is a reaction to the marker, not to anything new on the floor at that frame
- **If it goes live** · it would be blended over both orientations like live, the past-only test (42) would need the new channels rebuilt from raw tracking, and the model page would need to say the model is told when the screen has happened

### Promotion

- The owner put it live on 2026-11-30 despite the steadiness miss
- **Past-only test** · the screen-set channels moved into `R/screen_spot.R` (`spot_channels()`), shared by `57_screen_spot_cache.R` (reproduces the trained cache bit for bit) and `42_test_past_only_episodes.R`, which now rebuilds them from raw tracking. 199 of 199 rows pass, including the rows before the pick frame where the scrambled future holds the pick frame itself
- `58_promote_spot.R` keeps the outgoing blended folds in `02_cache/v2_blend_2026-11-29/tf/` (`SEQ_BLEND_DIR`), checks that choosing the mirror rule's side reproduces the run's saved forecasts, copies the networks into `02_cache/tf/`, writes forecasts blended over both orientations, reruns 06, 44 and 45, and freezes release `live_2026-11-30_spot` (65 files, the rerun from the release copies matches exactly)
- On the 1,463 graded screens · main curve 1.075 against 1.098 for the model it replaced, 0.023 better (0.013 to 0.033), 9 of 10 games. Every frame weighted evenly 0.036 better, all 10. Before the screen 1.251, after 0.601. 0.118 better than the logistic baseline. Top coverage right at −0.4 s 56.1%, at the pick frame 69.4%. Switch AUC 0.79
- Example Play (blended) · under + drop 80% at the screen and 72% at +1.0 s, with no jump at +0.64 s

## History spacing and length on the screen-spot model

The owner asked on 2026-11-30 to rerun the spacing grid on the live screen-spot model, since its inputs changed after the first grid (no turn, screen-set inputs from the spot, level hold frozen at the pick frame). Set up and started 2026-11-30 about 17:00.

- **Same six settings as the first grid** · `sp2_m21`, `sp1_m41`, `sp5_m5`, `sp2_m11`, `sp1_m5`, `sp5_m13`, each run `b2_trailing_noturn_spot_sp<k>_m<n>_s1-4` with live's flags (`--drop=turn --spot`) plus `--spacing=<k> --moments=<n>`
- **Start-noise control** · live retrained with starts 5–8 (`b2_trailing_noturn_spot_s5-8`), since the 0.006 noise came from the older model
- **Reference** · live's unblended folds (`b2_trailing_noturn_spot_s1-4`), so the orientation blend enters neither side. A setting put forward would be blended before going live
- **Long history** · `57_screen_spot_cache.R --wide` (new option) adds the screen-set channels to the wide cache and writes `sequences_pairs_trailing_wide_spot.rds`. `03_train_transformer.R` reads it for histories over 1.6 s when `--spot` is on. It equals the live spot cache on every shared frame for every input but level hold, and level hold from −2 s on. As in the first grid, only the 2.4 s run reads the corrected hold before −2 s
- **Smoke runs** (3 epochs, fold 114243) · `sp5_m13` 67 s, `sp1_m41` 194 s, each read the intended cache
- **Training** · 70 folds in one queue (`scratchpad` queue script), started only while 12 GB is free and at most 12 at once, 2 minutes apart, heaviest settings first
- **Scoring** · `50_spacing_compare.R --spot` (new option), same windows and intervals as the first grid. Outputs in `screen_coverage/03_outputs/experiments_spacing/spot/`

### How it will be judged

Written before training, the same rule as the first grid.

- A setting replaces live only if it beats live on the main curve by more than the new start noise with an interval below 0, and is not worse on the after window (+0.52 s to +1.5 s)
- The five conditions against matched are not rechecked, since live already clears them by a wide margin
- A setting put forward would also need the past-only test and the orientation blend

### Results

All 70 folds finished 2026-12-01 about 00:40. Lower log loss is better, difference is run minus live (both unblended), intervals resample whole games. Live is 1.073 on the main curve.

**Start noise is larger than assumed.** Live retrained with starts 5–8 scores −0.008 (−0.015 to −0.001) against live's own starts 1–4, better in 7 of 10 games. Starts 1–4 were an unlucky draw. Judged against starts 1–4 alone, any retrain looks better, so each setting is also paired against the average of both start sets (8 starts).

| Run | Spacing | History | Main vs live 1–4 (interval) | Main vs live 5–8 | Main vs both live start sets (interval) | −2 to −1 s vs both | After vs both |
| --- | --- | --- | --- | --- | --- | --- | --- |
| live 5–8 | 0.2 s | 1.6 s | −0.008 (−0.015 to −0.001) | | | | |
| `sp1_m41` | 0.04 s | 1.6 s | −0.009 (−0.016 to −0.002) | −0.001 | −0.005 (−0.011 to +0.002) | −0.006 | −0.007 |
| `sp2_m21` | 0.08 s | 1.6 s | −0.003 (−0.013 to +0.007) | +0.005 | +0.001 (−0.008 to +0.011) | −0.002 | −0.010 |
| `sp5_m13` | 0.2 s | 2.4 s | −0.005 (−0.013 to +0.003) | +0.003 | −0.001 (−0.006 to +0.004) | −0.004 | +0.001 |
| `sp5_m5` | 0.2 s | 0.8 s | −0.010 (−0.019 to −0.001) | −0.002 | −0.006 (−0.014 to +0.001) | +0.001 | −0.010 |
| `sp2_m11` | 0.08 s | 0.8 s | −0.008 (−0.017 to −0.001) | −0.000 | −0.004 (−0.011 to +0.002) | −0.004 | −0.009 |
| `sp1_m5` | 0.04 s | 0.16 s | −0.007 (−0.015 to +0.002) | +0.001 | −0.003 (−0.009 to +0.004) | +0.002 | −0.005 |

By time against live 1–4 (−2 s, pick frame, +1.2 s) · `sp5_m5` +0.014, −0.020, −0.021 · `sp1_m5` +0.015, −0.023, −0.014 · `sp5_m13` +0.001, −0.003, +0.001 · live 5–8 +0.004, −0.018, −0.012. Full tables in `screen_coverage/03_outputs/experiments_spacing/spot/` (`windows.csv`, `by_time.csv`, `verdict.csv`, `vs_both_live_starts.csv`).

- **By the rule as written, three settings replace live** · `sp5_m5`, `sp2_m11` and `sp1_m41` beat live 1–4 by more than start noise (0.008) with intervals below 0 and are not worse after the screen
- **That pass comes from live's unlucky starts.** Live retrained with starts 5–8 would pass the same rule. Against starts 5–8, or both start sets together, no setting is better and every interval crosses 0
- **Closest again · `sp5_m5`** (5 moments 0.2 s apart, 0.8 s), −0.006 (−0.014 to +0.001) against both start sets, the same size and direction as in the first grid (−0.006)

### Reading the results

- **Live stays live.** No spacing or length beats 9 × 0.2 s by more than a new set of random starts does
- **The screen-spot inputs took over the history's job after the screen.** In the first grid, longer or finer histories cost +0.005 to +0.038 after the screen and very short ones +0.021. Now every setting is level or better there (−0.010 to +0.001 against both start sets). The highest and lowest level since the screen and the spot-relative position carry the memory the history used to
- **Short histories still cost at −2 s** (`sp5_m5` and `sp1_m5` about +0.014 against live 1–4 there, live 5–8 +0.004), where 0.8 s or less can't see the play forming. Smaller than in the first grid (+0.030)
- **The rule needs a reference with more starts.** One set of four starts moved live by 0.008, the size of the threshold. A future rule should compare against both start sets of live
- **If tested further** · `sp5_m5` with starts 5–8 would settle whether 0.8 s matches 1.6 s with 8 starts each. It trains a little faster, but nothing here says it predicts better

### 5 × 0.2 s with starts 5–8

The owner said retrain it (2026-12-01), to settle with 8 starts on each side whether 0.8 s of history matches live's 1.6 s.

- **Run** · `b2_trailing_noturn_spot_sp5_m5_s5-8`, the same flags as `sp5_m5` with `--seeds=5,6,7,8`
- **Compared** · the average of each screen's loss over the two start sets of `sp5_m5` against the same for live (both unblended). Also starts 5–8 against starts 5–8 on their own

### How it will be judged

Written before training.

- **0.8 s replaces 1.6 s** if it is better on the main curve with the interval below 0, and not worse by more than 0.006 on the −2 s to −1 s or after-screen windows
- **0.8 s ties 1.6 s** if the main-curve interval crosses 0. Live stays then, since it is already frozen and tested

### Results with 8 starts

All 10 folds finished 2026-12-01 about 09:30 (`59_eight_starts_compare.R`, outputs `eight_starts.csv` and `eight_starts_by_time.csv` in `screen_coverage/03_outputs/experiments_spacing/spot/`). Run minus live, both unblended, lower is better.

| Comparison | Main curve (interval) | Games worse | −2 to −1 s | After the screen |
| --- | --- | --- | --- | --- |
| 0.8 s against live, 8 starts each | **−0.006** (−0.012 to −0.001) | 3 of 10 | −0.000 | −0.004 |
| Starts 5–8 only | −0.002 (−0.008 to +0.005) | 4 | −0.003 | +0.008 |
| Starts 1–4 only | −0.010 (−0.020 to −0.001) | 2 | +0.002 | −0.015 |
| Live, starts 5–8 minus 1–4 | −0.008 (−0.015 to −0.001) | 3 | +0.003 | −0.009 |
| 0.8 s, starts 5–8 minus 1–4 | +0.001 (−0.008 to +0.009) | 6 | −0.002 | +0.013 |

By time, 8 starts each · −2 s +0.009 (+0.002 to +0.015, 7 of 10 games worse) · −1.2 s −0.003 · −0.4 s −0.007 · pick frame −0.014 (−0.022 to −0.005, 2 worse) · +0.4 s −0.008 · +1.2 s −0.005 · +1.52 s +0.012.

- **By the rule written before training, 0.8 s replaces 1.6 s.** The main curve is better with the interval below 0 (−0.006, −0.012 to −0.001), and neither the −2 to −1 s nor the after window is worse
- **The pass is narrow.** The interval's upper end is −0.001, and starts 5–8 alone give −0.002 with an interval across 0. The gain is about the size of one set of four starts moving live (0.008)
- **Where it gains and loses** · best at the pick frame (−0.014) and the 0.8 s before it. Worse at −2 s (+0.009) and at the last frame (+0.012), the two ends where a shorter history sees less of the play
- **Not live.** Putting it live would need the orientation blend, the past-only test on the 0.8 s history, a new release and the model page. The owner decides

### Does 0.8 s move more on the pick frame

The owner asked to check whether the 0.8 s history's gain at the pick frame is a bigger reaction to the screen-set flag rather than a better prediction (`60_pick_frame_move.R`, outputs `pick_frame_move.csv` and `pick_frame_move_paired.csv`). Move is each defender's prediction change from the frame before the pick frame to the pick frame, in points, as in `53_mirror_hold_compare.R`.

| Model and starts | Guard median / mean move | Big median / mean move | Moves over 15 pts (guard / big) |
| --- | --- | --- | --- |
| live 1–4 | 9.6 / 13.0 | 11.0 / 12.4 | 428 / 479 |
| live 5–8 | 9.6 / 13.0 | 11.3 / 12.8 | 424 / 484 |
| 0.8 s 1–4 | 9.9 / 13.1 | 11.1 / 12.4 | 443 / 477 |
| 0.8 s 5–8 | 9.5 / 12.8 | 11.6 / 12.8 | 414 / 483 |

- **Same size move.** 0.8 s minus live, each averaged over both start sets · guard −0.03 points (−0.58 to +0.53), big +0.01 (−0.39 to +0.38). Large moves are as common. Nearby frames (−0.4 s to +0.48 s) move the same too (guard 1.71 against 1.72 points, big 2.07 against 2.07)
- **Same start, better finish.** On the frame before the pick frame the two score the same (log loss 0.865 against 0.866, −0.001, −0.011 to +0.010). On the pick frame 0.8 s scores 0.783 against 0.797, −0.014 (−0.022 to −0.005). The move is the same size but lands closer to the recorded coverage
- **The move toward each defender's recorded coverage is the same** (guard +7.8 against +7.6 points, big +6.8 against +6.8). The gain is in the joint coverage, how the two defenders' predictions pair up
- **Reading** · the concern does not hold. The 0.8 s history does not jump harder when the screen is set. It aims the same move a little better, plausibly because less pre-screen history competes with the screen-set inputs once the screen comes

### Promotion

- The owner put the 0.8 s history live on 2026-12-01. Starts 1–4 ship (4 networks per game, as always)
- **Past-only test** · `42_test_past_only_episodes.R --run=b2_trailing_noturn_spot_sp5_m5_s1-4` passes 199 of 199 rows
- `61_promote_short.R` keeps the outgoing 1.6 s folds in `02_cache/v2_spot_2026-11-30/tf/` (`SEQ_SPOT_DIR`), checks the mirror rule's side reproduces the run's saved forecasts, blends over both orientations, reruns 06, 44 and 45 and freezes release `live_2026-12-01_short` (65 files, rerun from the copies matches exactly)
- On the 1,463 graded screens · main curve 1.065 against 1.075, 0.010 better (0.001 to 0.020), 8 of 10 games. Every frame weighted evenly 0.008 better (−0.001 to 0.017). Before the screen 1.247, after 0.586. 0.128 better than the logistic baseline (0.106 to 0.149). Top coverage right at −0.4 s 56.5%, at the pick frame 70.3%. Switch AUC 0.79
- 46,115 numbers per start (step vectors 5 × 32 in place of 9 × 32)
