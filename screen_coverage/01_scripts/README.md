# Screen coverage scripts

Every script here builds something the live site or the live model uses. Retired scripts sit in `zz_Archive/` (see
its [README](zz_Archive/README.md)).

## Folders

| Folder | What its scripts do |
| --- | --- |
| `01_inputs/` | Build the rows, movement histories, player positions and in-game tendencies the models read |
| `02_models/` | Fit the one-moment logistic, train the transformer, test it, blend it over both sides of the floor and make it live |
| `03_evaluation/` | Score the live model against the comparison models and the simple guesses |
| `04_site/` | Write the data, figures and tables the site and the README show |
| `R/` | Shared helpers, sourced by the scripts above |
| `zz_Archive/` | Retired experiments and earlier promotions, kept as written |

- Files are numbered in run order within each folder
- Run every command from the repository root
- Each script's header says what it reads, what it writes and the checks it runs

## Rebuild from scratch

Needs R 4.4 and the SkillCorner data in `data/`. `renv.lock` at the repository root records the package versions the
results were built with.

```r
install.packages("renv")
renv::restore(lockfile = "renv.lock")
torch::install_torch()
```

- Without renv, `install.packages(c("data.table", "jsonlite", "shiny", "nnet", "xgboost", "glmnet", "mclust",
  "lpSolve", "ggplot2", "patchwork", "scales", "digest", "torch"))` installs the same packages at their newest versions
- The whole rebuild takes about 11 hours on one CPU thread, almost all of it the 30 transformer folds in step 3
- The site's GitHub workflow only checks, tests and builds `web/`. It never runs these scripts, so a green deploy says
  nothing about whether this pipeline reproduces

### 1. Shared caches

```bash
Rscript play_viewer/01_app/build_cache.R
Rscript web/scripts/explore/build.R --bundles
Rscript archetypes/01_scripts/build_features.R
Rscript archetypes/01_scripts/cluster_archetypes.R
```

- `cluster_archetypes.R` rewrites `archetypes/03_outputs/offense_membership.csv`, which `01_inputs/05` checks its
  all-games positions against

### 2. Inputs

```bash
Rscript screen_coverage/01_scripts/01_inputs/01_logistic_baseline.R
Rscript screen_coverage/01_scripts/01_inputs/02_build_sequences.R
Rscript screen_coverage/01_scripts/01_inputs/02_build_sequences.R --variant=B
Rscript screen_coverage/01_scripts/01_inputs/03_window_anchors.R
Rscript screen_coverage/01_scripts/01_inputs/04_audit_timing.R
Rscript screen_coverage/01_scripts/01_inputs/05_fold_positions.R
Rscript screen_coverage/01_scripts/01_inputs/06_build_personnel.R
Rscript screen_coverage/01_scripts/01_inputs/07_episode_predictions.R
Rscript screen_coverage/01_scripts/01_inputs/08_coverage_experiments.R
Rscript screen_coverage/01_scripts/01_inputs/09_trailing_motion.R
Rscript screen_coverage/01_scripts/01_inputs/10_screen_spot_cache.R
Rscript screen_coverage/01_scripts/01_inputs/11_prior_tendencies.R
```

- The `--variant=B` cache feeds the roll-lane figures and the viewer's Roll Lanes toggle (`04_site/04`)
- `07` and `08` skip two checks on a fresh rebuild, since they compare against models from earlier in the project
  - `07` leaves the old live model's forecast empty in `predictions.rds`. Nothing on the site reads it
  - `08` skips the B4 and B5 checks, which need the matched baseline. The live model needs only the B2 cache

### 3. Models

The one-moment logistic first.

```bash
Rscript screen_coverage/01_scripts/02_models/01_logistic_nohist.R
```

Then three transformer runs, one fold per held-out game. Each fold takes about 20 minutes on one CPU thread, so a run
of 10 games takes about 3.5 hours.

```r
base <- c("--data=episodes_v2", "--personnel", "--positions=hard", "--pos-into=switch", "--memory=no",
          "--seeds=1,2,3,4", "--pairs", "--motion=trailing", "--drop=turn", "--spot")
runs <- list(
  "b2_trailing_noturn_spot_sp5_m5_prior_s1-4"  = c("--tendencies=prior", "--spacing=5", "--moments=5"),
  "b2_trailing_noturn_spot_nohist_prior_s1-4"  = c("--tendencies=prior", "--history=none"),
  "b2_trailing_noturn_spot_sp5_m5_s1-4"        = c("--spacing=5", "--moments=5"))
for (run in names(runs)) {
  for (g in jsonlite::fromJSON("data/matches.json")$id) {
    out <- paste0("--out-dir=screen_coverage/02_cache/experiments/coverage_product/", run)
    system2("Rscript", c("screen_coverage/01_scripts/02_models/02_train_transformer.R", paste0("--fold=", g),
                         base, runs[[run]], out))
  }
}
```

- `sp5_m5_prior` is the live model, with 0.8 s of history and in-game tendencies from earlier possessions
- `nohist_prior` is the one-moment transformer, the same inputs at the prediction frame only
- `sp5_m5` is the previous live model, with tendencies from the whole game so far

Test the live run, blend the two comparison runs, then make the live model live.

```bash
Rscript screen_coverage/01_scripts/02_models/03_test_past_only_episodes.R --run=b2_trailing_noturn_spot_sp5_m5_prior_s1-4
Rscript screen_coverage/01_scripts/02_models/04_blend_run.R --run=b2_trailing_noturn_spot_nohist_prior_s1-4 --out=screen_coverage/02_cache/nohist_2026-12-05/tf
Rscript screen_coverage/01_scripts/02_models/04_blend_run.R --run=b2_trailing_noturn_spot_sp5_m5_s1-4 --out=screen_coverage/02_cache/v2_short_2026-12-01/tf
Rscript screen_coverage/01_scripts/02_models/05_promote_prior.R
```

- `05` blends the live run into `screen_coverage/02_cache/tf/`
- It then runs `04_site/01`, `02` and `03` itself and freezes the release `live_2026-12-05_prior`

### 4. Evaluation

```bash
Rscript screen_coverage/01_scripts/03_evaluation/01_compare_models.R
Rscript screen_coverage/01_scripts/03_evaluation/02_baseline_importance.R
Rscript screen_coverage/01_scripts/03_evaluation/03_calibration.R
Rscript screen_coverage/01_scripts/03_evaluation/04_confusion_matrices.R
Rscript screen_coverage/01_scripts/03_evaluation/05_call_diagnostics.R
```

`06_orientation_blend`, `07_evaluate` and `08_evaluate_horizons` score models from earlier in the project. Their saved
outputs stay in `03_outputs/`, and a fresh rebuild leaves them as they are.

### 5. Site data and figures

```bash
Rscript screen_coverage/01_scripts/04_site/04_lane_figures.R
Rscript screen_coverage/01_scripts/04_site/05_review_sample.R
Rscript screen_coverage/01_scripts/04_site/06_example_play.R
Rscript screen_coverage/01_scripts/04_site/07_matrices_by_frame.R
Rscript screen_coverage/01_scripts/04_site/08_readme_figure.R
Rscript web/scripts/explore/build.R coverage
```

Then build the site in `web/` (see [web/README.md](../../web/README.md)).

## Old and new names

The scripts were regrouped on 2026-12-06. Older notes in `docs/project/` and saved files still use the old names.

| Old name | New name |
| --- | --- |
| `01_logistic_baseline.R` | `01_inputs/01_logistic_baseline.R` |
| `02_build_sequences.R` | `01_inputs/02_build_sequences.R` |
| `13_window_anchors.R` | `01_inputs/03_window_anchors.R` |
| `37_audit_timing.R` | `01_inputs/04_audit_timing.R` |
| `28_fold_positions.R` | `01_inputs/05_fold_positions.R` |
| `29_build_personnel.R` | `01_inputs/06_build_personnel.R` |
| `39_episode_predictions.R` | `01_inputs/07_episode_predictions.R` |
| `41_coverage_experiments.R` | `01_inputs/08_coverage_experiments.R` |
| `46_trailing_motion.R` | `01_inputs/09_trailing_motion.R` |
| `57_screen_spot_cache.R` | `01_inputs/10_screen_spot_cache.R` |
| `62_prior_tendencies.R` | `01_inputs/11_prior_tendencies.R` |
| `63_logistic_nohist.R` | `02_models/01_logistic_nohist.R` |
| `03_train_transformer.R` | `02_models/02_train_transformer.R` |
| `42_test_past_only_episodes.R` | `02_models/03_test_past_only_episodes.R` |
| `64_blend_run.R` | `02_models/04_blend_run.R` |
| `66_promote_prior.R` | `02_models/05_promote_prior.R` |
| `65_compare_models.R` | `03_evaluation/01_compare_models.R` |
| `67_baseline_importance.R` | `03_evaluation/02_baseline_importance.R` |
| `15_calibration.R` | `03_evaluation/03_calibration.R` |
| `22_confusion_matrices.R` | `03_evaluation/04_confusion_matrices.R` |
| `23_call_diagnostics.R` | `03_evaluation/05_call_diagnostics.R` |
| `55_orientation_blend.R` | `03_evaluation/06_orientation_blend.R` |
| `04_evaluate.R` | `03_evaluation/07_evaluate.R` |
| `40_evaluate_horizons.R` | `03_evaluation/08_evaluate_horizons.R` |
| `06_export_live.R` | `04_site/01_export_live.R` |
| `44_export_cues.R` | `04_site/02_export_cues.R` |
| `45_export_scout.R` | `04_site/03_export_scout.R` |
| `09_lane_figures.R` | `04_site/04_lane_figures.R` |
| `35_review_sample.R` | `04_site/05_review_sample.R` |
| `25_example_play.R` | `04_site/06_example_play.R` |
| `26_matrices_by_frame.R` | `04_site/07_matrices_by_frame.R` |
| `27_readme_figure.R` | `04_site/08_readme_figure.R` |

- Labels saved inside data files keep the old names, for example `source = "28_fold_positions.R"` or the release
  manifest's `promotion_script`
- That way a rerun writes the same files as before
