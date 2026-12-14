# Progress

Updated 2026-12-06 (screen coverage scripts regrouped by job, retired ones in `screen_coverage/01_scripts/zz_Archive/`, fresh-rebuild guide in `screen_coverage/01_scripts/README.md`).

## Current phase

Screen coverage product plan (`docs/project/Screen_Coverage_Product_Model_Dashboard_Plan_20261120.html`), all part of the Dec 17 entry, aiming to finish by Dec 11. Work stops after each phase for the owner's review.

| Phase | What | Status |
| --- | --- | --- |
| 2 | Freeze and reproduce the live model | Done 2026-11-21 |
| 3 | Replay prototype (screen selection, Reveal, phone layout) and the 40–60-play review panel | Pass 1 done and summarised 2026-11-23 · Pass 2 (12 plays, blind) due about 2026-11-26 |
| 4 | Timing, episode ownership and per-time eligibility | Done 2026-11-24 · window ends at +1.5 s, a pass by the handler stops the forecast (episode rules version 2) |
| 5 | Evaluation report and matched baseline. Owner picks the primary score | Done 2026-11-27 · policy frozen, evaluator, live model scored (5a), matched baseline retrained on the episode rows (5b) |
| 6 | B4, B2, B5 one at a time, then combinations | Done 2026-11-27 · B2 best (main 1.121 against matched 1.128), one switch short on condition 5. No combinations. Owner made B2 live 2026-11-28 (release live_2026-11-28_pairs) |
| 7 | Replay and scouting dashboard | Core done 2026-11-28 · export schema 2, card states, Observed Cues, Scout tab, leak audit. Not complete against plan section 7 · no forecast on phone-width courts, no "no clear favorite" state (owner's rule pending), no reviewed-pattern filters (after Pass 2) |
| — | README, pitch video, submission | Due Dec 17 (internal) |

## Completed

- Phase 2 · release `live_2026-11-19_switch_positions` frozen (`screen_coverage/01_scripts/34_freeze_release.R`). Saved networks and a one-start retrain reproduce exactly, past-only test passes, weighted scores unchanged, web checks pass.
- Phase 3 · pause-and-reveal Screen Coverage Read (pinned screens, Predict / Full review, phone layout), review panel (`?review`), 50-play sample (`35_review_sample.R`). Task definition and review instructions in `docs/project/coverage_product_task.md`.
- Phase 3 · play review Pass 1 (50 of 50) summarised by `36_review_summary.R`. Findings, candidate episode-boundary rules and gallery in `docs/project/coverage_review_findings.md`.
- Phase 4 · timing audit (`37_audit_timing.R`), episode and eligibility rules (`R/episode_eligibility.R`), availability sensitivities on the logistic baseline (`38_availability_sensitivity.R`). Write-up in `docs/project/coverage_timing_audit.md`. Owner's choices 2026-11-24 · +1.5 s window end and a stop at the handler's pass. 124,664 eligible rows over all 1,496 five-coverage screens.
- Phase 5a · evaluation policy frozen in `docs/project/coverage_product_task.md`. `39_episode_predictions.R` (inputs and forecasts on the episode rows, all build checks pass) and `40_evaluate_horizons.R` (the evaluator). Report in `docs/project/coverage_evaluation_report.md`. Live main curve 1.118 against the logistic's 1.205.
- Phase 5b · matched baseline retrained on the episode rows (`03_train_transformer.R --data=episodes_v2`), starts 1–4 and 5–8. Main curve 1.128 (live 1.118), much better after +0.5 s. Random starts move it by about 0.005.
- Phase 6 · B4 (two show numbers), B2 (pair distances and closing speeds) and B5 (players first, then time) trained and scored. Write-up in `docs/project/coverage_experiments.md`. B2 sharpens the read after the screen (+0.8 s log loss 0.628 against 0.733) and fails only the switch-alert condition (104 against 105). The owner made B2 live 2026-11-28 · past-only test `42_test_past_only_episodes.R` passes 199 of 199, promotion and release by `43_promote_pairs.R`, model and reads pages updated.
- Phase 7 step 1 · export schema 2 (`06_export_live.R`, all 1,496 screens to +1.5 s with each frame's status and each screen's stop) and the card's forecast states (`web/src/lib/coverage.ts`, `coverageView.svelte.ts`, `CoveragePanel.svelte`). 118 web tests pass.
- Phase 7 · Observed Cues card (`44_export_cues.R` writes `coverage_cues.json`, `web/src/lib/cues.ts`, `CuesPanel.svelte`, Display toggle Observed Cues). Each screen defender's depth, distances and closing speeds at the frame, the live model's own inputs, past-only. 121 web tests pass.
- Phase 7 · Scout tab (`45_export_scout.R` writes `coverage_scout.json`, `web/src/lib/scout.ts`, `CoverageScout.svelte`, Screen Coverage menu · Scout, `#/coverage-scout`). Five filter groups, forecast at a chosen moment, recorded share with 95% intervals beside the average forecast, Open before screen pins and opens the play. 133 web tests pass.
- Phase 7 · answer-leak audit (`docs/project/coverage_leakage_audit.md`). No forecast shows ahead of playback. The recorded coverage now waits for the pick frame on the court tags, the trace hover cards and the card's no-forecast reason. 136 web tests pass.
- Pitch script drafted 2026-12-06 · `docs/project/pitch_script.md`, 426 spoken words (about 2:50) with on-screen notes, numbers from `README.md`. The organizers raised the video limit to 3 minutes (owner, 2026-12-06), with four required points · what, why, how, implications and open-source potential. Confirm the limit on the portal before recording
- Scripts regrouped 2026-12-06 · 32 live scripts in `01_inputs/`, `02_models/`, `03_evaluation/` and `04_site/`, numbered in run order. 35 retired scripts in `zz_Archive/`. Comments and spacing reworked, code unchanged apart from paths. Guide and old-to-new names in `screen_coverage/01_scripts/README.md`.
- Screen Coverage EDA section 11 added 2026-12-14 · ball handlers, coverage faced and the pull-up three (season files), with a leakage test. The handler-and-screener season profile beats league shares only while it includes the ten games (1.505 in, 1.529 out, league 1.519), so it stays scouting context. Predicting Switches refreshed the same day to the 2026-12-05 live model, its text now says 0.8 s history

## Next action

- Owner · Pass 2 on the 12 marked plays about 2026-11-26, without opening `review_component_check.csv` or the strata file. Export to `screen_coverage/03_outputs/product_review/review_cases.csv` again.
- Then rerun `zz_Archive/36_review_summary.R` for pass agreement and close Phase 3.
- Live model since 2026-12-05 · the screen-spot model with a 0.8 s history and in-game tendencies from earlier possessions only (release `live_2026-12-05_prior`, `02_models/05_promote_prior.R`). Main curve 1.064. Comparisons in `03_outputs/model_comparison/` · one-moment transformer 1.071 (history adds 0.007, interval crosses 0), one-moment logistic baseline 1.168 (`63_logistic_nohist.R`). Only coarser spacing (0.4 s) is untried
- Owner · the card's clear-favorite rule (45% and 10 points right about 64% of the time, 60% and 20 points about 75%). The live model now reads to +1.5 s, so the card can show it after +0.5 s too.

## Blockers and dependencies

- Pass 2 agreement closes Phase 3. The helpful-from check against the Pass 1 stamps waits for Pass 2. `02_models/03_test_past_only_episodes.R` runs before any promotion of a network trained on the episode rows.
