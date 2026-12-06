# Archived screen coverage scripts

Scripts that no longer build anything the live site or the live model uses. They keep their original numbers, so
`docs/project/decision_log.md` and older notes still point at the right file.

- Each still finds the repository root and the helpers in `../R/`
- Many need models or caches from earlier in the project, so a fresh rebuild does not run them
- The live pipeline is in the folders next to this one (see [../README.md](../README.md))

## Earlier promotions and releases

Each made an earlier model live or froze it. `02_models/05_promote_prior.R` makes the current live model.

| Script | What it did |
| --- | --- |
| `21_promote_main_curve.R` | Main-curve model live (2026-11-15) |
| `33_promote_switch_positions.R` | Switch-part positions model live (2026-11-19) |
| `34_freeze_release.R` | First frozen release (2026-11-21) |
| `43_promote_pairs.R` | B2 live (2026-11-28) |
| `47_promote_trailing.R` | Trailing B2 live (2026-11-28) |
| `52_promote_noturn.R` | Trailing B2 without turn live (2026-11-29) |
| `56_promote_blend.R` | Orientation blend live (2026-11-29) |
| `58_promote_spot.R` | Screen-spot model live (2026-11-30) |
| `61_promote_short.R` | Screen-spot model with 0.8 s of history live (2026-12-01) |

## Roll-lane experiment

Roll-lane inputs were dropped. `04_site/04_lane_figures.R` stays live for the viewer's Roll Lanes toggle.

| Script | What it did |
| --- | --- |
| `07_test_lane_geometry.R` | Checks of the roll-lane geometry |
| `08_evaluate_lanes.R` | Roll-lane variants against the live model |
| `10_lane_diagnostics.R` | Why the roll-lane inputs did not help |
| `11_screen_pop_drive.R` | Quick screening of the pop and drive options |

## Screen timing experiment

Telling the model when the screen comes was dropped.

| Script | What it did |
| --- | --- |
| `16_screen_timing_check.R` | Whether knowing where or when the screen gets set helps the over or under read |
| `17_time_to_screen.R` | First step of a two-step model, time until the screen |
| `18_timing_compare.R` | Coverage model with and without the time to the screen |
| `19_timing_stress.R` | Coverage read when the time-to-screen estimate is wrong |
| `20_hoop_speed_compare.R` | Each player's speed toward or away from the hoop as an input |

## Input and history comparisons

Each settled one choice that the live model now carries.

| Script | What it did |
| --- | --- |
| `30_logistic_personnel.R` | Logistic baseline with the personnel inputs |
| `31_personnel_compare.R` | Personnel inputs against the live models |
| `32_switch_head_compare.R` | Scores for each part of the read, live against the personnel versions |
| `38_availability_sensitivity.R` | When each input becomes known, on the logistic baseline |
| `48_history_compare.R` | What the 1.6 s history adds to trailing B2 |
| `49_wide_history_cache.R` | Wider history cache for the spacing and length runs |
| `50_spacing_compare.R` | History spacing and length on trailing B2 |
| `51_input_importance.R` | How much the live model leaned on each input |
| `53_mirror_hold_compare.R` | Both sides of the floor, and no level hold |
| `54_level_memory.R` | Level memory that needs a clear move (`02_train_transformer.R --level-memory` reads it) |
| `59_eight_starts_compare.R` | Five moments 0.2 s apart against live with eight random starts each |
| `60_pick_frame_move.R` | Whether the 0.8 s history moves more on the pick frame |

## Replaced by newer scripts

| Script | Replaced by |
| --- | --- |
| `05_test_past_only.R` | `02_models/03_test_past_only_episodes.R`, the same test on the episode rows |
| `12_baseline_importance.R` | `03_evaluation/02_baseline_importance.R`, on the one-moment logistic |
| `14_weighted_scores.R` | `03_evaluation/01_compare_models.R` |

## One-off jobs

| Script | What it did |
| --- | --- |
| `24_rename_soft_to_drop.R` | Renamed the coverage "soft" to "drop" in saved files (already applied) |
| `36_review_summary.R` | Summary of the owner's play review (2026-11-23) |
