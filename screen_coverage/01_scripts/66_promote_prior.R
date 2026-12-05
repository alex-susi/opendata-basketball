## ═════════════════════════════════════════════════════════════════════════════
# Screen coverage, step 66: make the live model with in-game tendencies from earlier possessions only live, and freeze
# it (owner, 2026-12-05).
#   Rscript screen_coverage/01_scripts/66_promote_prior.R
#
# The owner asked that a defense's in-game tendencies count only screens from earlier possessions
# (62_prior_tendencies.R). The live network is unchanged otherwise, retrained with the new shares as
#   03_train_transformer.R --fold=<game> --data=episodes_v2 --personnel --positions=hard --pos-into=switch
#     --memory=no --seeds=1,2,3,4 --pairs --motion=trailing --drop=turn --spot --tendencies=prior
#     --spacing=5 --moments=5 --out-dir=02_cache/experiments/coverage_product/b2_trailing_noturn_spot_sp5_m5_prior_s1-4
# This is a change of rule chosen by the owner, so it ships whatever its score. 65_compare_models.R reports it against
# the model it replaces.
#
#   1. Keeps the outgoing live folds (0.8 s, game-long tendencies, blended) in 02_cache/v2_short_2026-12-01/tf/
#      (SEQ_SHORT_DIR). They are also frozen as release live_2026-12-01_short.
#   2. Blends the new networks over both court orientations into 02_cache/tf/ with 64_blend_run.R --live, which first
#      checks that choosing the mirror rule's side gives the run's saved forecasts.
#   3. Reruns 06_export_live.R, 44_export_cues.R and 45_export_scout.R.
#   4. Freezes release live_2026-12-05_prior and reruns the blend from the release copies (64_blend_run.R --repro).
#
# Needs 42_test_past_only_episodes.R --run=b2_trailing_noturn_spot_sp5_m5_prior_s1-4 to have passed (its CSV is
# checked, including the new same-possession control). Writes screen_coverage/03_outputs/releases/<id>/
# (manifest.json, files.csv, folds.csv, repro_probabilities.csv).
## ═════════════════════════════════════════════════════════════════════════════

source_root <- function() {
  args <- commandArgs(FALSE)
  script <- sub("^--file=", "", grep("^--file=", args, value = TRUE))
  normalizePath(file.path(dirname(normalizePath(script)), "..", ".."), winslash = "/")
}
root <- source_root()
suppressPackageStartupMessages(library(data.table))
source(file.path(root, "screen_coverage", "01_scripts", "R", "predictions.R"))
source(file.path(root, "screen_coverage", "01_scripts", "R", "past_only.R"))
source(file.path(root, "screen_coverage", "01_scripts", "R", "pair_geometry.R"))
source(file.path(root, "screen_coverage", "01_scripts", "R", "screen_spot.R"))
source(file.path(root, "screen_coverage", "01_scripts", "R", "window_weights.R"))
cache_dir <- file.path(root, "screen_coverage", "02_cache")
ep_dir <- file.path(cache_dir, "episodes_v2")
RUN <- "b2_trailing_noturn_spot_sp5_m5_prior_s1-4"
CACHE <- "sequences_pairs_trailing_spot.rds"
tf_dir <- file.path(cache_dir, "tf")
snap_dir <- do.call(file.path, c(list(root), SEQ_SHORT_DIR))
RELEASE_ID <- LIVE_RELEASE
stopifnot(identical(RELEASE_ID, "live_2026-12-05_prior"), identical(BLEND_TAU, 1))
rel_dir <- file.path(cache_dir, "releases", RELEASE_ID)
out_dir <- file.path(root, "screen_coverage", "03_outputs", "releases", RELEASE_ID)
dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)
rscript <- file.path(R.home("bin"), "Rscript")
sha256 <- function(path) digest::digest(file = path, algo = "sha256")
run_step <- function(script, args = character(0)) {
  st <- system2(rscript, c(shQuote(file.path(root, "screen_coverage", "01_scripts", script)), shQuote(args)))
  if (st != 0) stop(script, " failed")
}

# The past-only test of the networks being promoted must have passed, with the same-possession control.
pot <- fread(file.path(root, "screen_coverage", "03_outputs", "past_only_test", sprintf("past_only_test_episodes_%s.csv", RUN)))
must <- c("matches_cache_logistic", "matches_cache_transformer", "future_scrambled_inputs_same_logistic",
          "future_scrambled_inputs_same_transformer", "future_scrambled_prediction_same_logistic",
          "future_scrambled_prediction_same_transformer", "control_scrambling_now_changes_inputs",
          "same_possession_scrambled_tendencies_same")
stopifnot(all(must %in% names(pot)), all(as.matrix(pot[, ..must])), all(pot$control_scrambling_now_changes_pairs, na.rm = TRUE),
          !any(pot$new_lookup_sees_future))
cat("Past-only test of", RUN, "passed on", nrow(pot), "rows\n")

L <- readRDS(file.path(cache_dir, "logistic_per_frame.rds"))
RW <- readRDS(file.path(ep_dir, "rows.rds"))
SQ <- readRDS(file.path(ep_dir, CACHE))
games <- sort(unique(L$X$game_id))
X <- RW$X





## ═════════════════════════════════════════════════════════════════════════════
## 01 - KEEP THE MODEL BEING REPLACED ------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

if (!dir.exists(snap_dir)) {
  old <- list.files(tf_dir, "^seqheads_[0-9]+(_seed[0-9]+[.]pt|[.]rds)$", full.names = TRUE)
  stopifnot(length(old) == 50L)
  o1 <- readRDS(file.path(tf_dir, sprintf("seqheads_%d.rds", games[1])))
  if (is.null(o1$blend) || !is.null(o1$tendencies) || !endsWith(o1$promoted_from, "b2_trailing_noturn_spot_sp5_m5_s1-4")) {
    stop("02_cache/tf/ does not hold the 0.8 s model with game-long tendencies")
  }
  dir.create(snap_dir, recursive = TRUE)
  stopifnot(all(file.copy(old, snap_dir)))
  for (f in list.files(snap_dir, "^seqheads_[0-9]+[.]rds$", full.names = TRUE)) {
    o <- readRDS(f)
    o$nets <- file.path(snap_dir, basename(o$nets))
    saveRDS(o, f)
  }
  cat("Outgoing live model (0.8 s, game-long tendencies) kept in", snap_dir, "\n")
}
stopifnot(length(list.files(snap_dir, "^seqheads_[0-9]+[.]rds$")) == 10L)





## ═════════════════════════════════════════════════════════════════════════════
## 02 - THE NEW FOLDS, BLENDED -------------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

o1 <- readRDS(file.path(cache_dir, "experiments", "coverage_product", RUN, sprintf("seqheads_%d.rds", games[1])))
stopifnot(identical(o1$data$tendencies$version, SO_FAR_PRIOR_VERSION), identical(o1$data$cache, CACHE), o1$k_steps == 5L,
          identical(o1$norm$feats, setdiff(SQ$feats, "turn")), identical(o1$best$seed, 1:4))
# Once the release is frozen, sections 02 and 03 are not rerun (a rerun would rewrite the live files it froze).
if (!dir.exists(rel_dir)) {
  run_step("64_blend_run.R", c(paste0("--run=", RUN), "--out=screen_coverage/02_cache/tf", "--live"))
  checks <- fread(file.path(tf_dir, "blend_checks.csv"))
  file.remove(file.path(tf_dir, "blend_checks.csv"))
  fwrite(checks, file.path(out_dir, "blend_checks.csv"))
}
checks <- fread(file.path(out_dir, "blend_checks.csv"))
for (g in games) {
  o <- readRDS(file.path(tf_dir, sprintf("seqheads_%d.rds", g)))
  stopifnot(identical(o$tendencies$version, SO_FAR_PRIOR_VERSION), endsWith(o$promoted_from, RUN))
}





## ═════════════════════════════════════════════════════════════════════════════
## 03 - THE SITE FILES ---------------------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

if (!dir.exists(rel_dir)) {
  run_step("06_export_live.R")
  run_step("44_export_cues.R")
  run_step("45_export_scout.R")
}





## ═════════════════════════════════════════════════════════════════════════════
## 04 - FREEZE THE RELEASE -----------------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

tf_files <- list.files(tf_dir, "^seqheads_[0-9]+(_seed[0-9]+[.]pt|[.]rds)$")
stopifnot(length(tf_files) == 50L)
SITE <- c("coverage_frames.json", "coverage_attention.json", "coverage_cues.json", "coverage_scout.json")
SOURCES <- c(file.path("screen_coverage", "02_cache", "tf", tf_files),
             file.path("screen_coverage", "02_cache", "episodes_v2",
                       c("rows.rds", "sequences.rds", "sequences_pairs.rds", "sequences_pairs_trailing.rds", CACHE,
                         "positions.rds", "predictions.rds", "tendencies_prior.rds", "logistic_nohist.rds")),
             file.path("screen_coverage", "02_cache", c("logistic_per_frame.rds", "per_frame_features.rds", "eligibility_rows.rds")),
             file.path("screen_coverage", "02_cache", "experiments", "personnel", "positions_by_fold.rds"),
             file.path("web", "public", "data", SITE))
release_path <- function(src) file.path(rel_dir, sub("^screen_coverage/02_cache/", "", sub("^web/public/data/", "site/", src)))
files <- data.table(path = SOURCES, release_path = sub(paste0("^", root, "/"), "", release_path(SOURCES)),
                    bytes = file.size(file.path(root, SOURCES)), sha256 = unname(vapply(file.path(root, SOURCES), sha256, "")))
manifest_path <- file.path(rel_dir, "manifest.json")
if (!dir.exists(rel_dir)) {
  for (k in seq_len(nrow(files))) {
    to <- file.path(root, files$release_path[k])
    dir.create(dirname(to), recursive = TRUE, showWarnings = FALSE)
    stopifnot(file.copy(file.path(root, files$path[k]), to, copy.date = TRUE))
    Sys.chmod(to, "0444")
  }
  cat("Copied", nrow(files), "files to", rel_dir, "\n")
}
files[, copy_matches := unname(vapply(file.path(root, release_path), sha256, "")) == sha256]
if (!all(files$copy_matches)) {
  print(files[copy_matches == FALSE])
  stop("Release copies differ from the live files")
}

# Rerun the blend from the release copies on every fold's episode rows.
run_step("64_blend_run.R", c(paste0("--repro=", file.path(rel_dir, "tf")),
                             paste0("--repro-csv=", file.path(out_dir, "repro_probabilities.csv"))))
repro <- fread(file.path(out_dir, "repro_probabilities.csv"))
repro <- merge(repro, checks[, .(test_game, unblended_check_max = pmax(prob_diff, heads_diff, att_diff, val_diff), rows_near_middle)],
               by = "test_game")
fwrite(repro, file.path(out_dir, "repro_probabilities.csv"))

folds <- rbindlist(lapply(games, function(g) {
  o <- readRDS(file.path(tf_dir, sprintf("seqheads_%d.rds", g)))
  data.table(test_game = g, val_game = o$val_game, train_games = paste(setdiff(games, c(g, o$val_game)), collapse = " "),
             site_rows = length(o$rows), episode_rows = length(o$episodes$rows), episode_screens = uniqueN(X$idx[o$episodes$rows]),
             seeds = paste(o$best$seed, collapse = " "), best_epochs = paste(o$best$epoch, collapse = " "),
             val_main_logloss = paste(round(o$best$val_logloss, 6), collapse = " "), train_seconds = round(o$seconds))
}))
fwrite(folds, file.path(out_dir, "folds.csv"))
o1 <- readRDS(file.path(tf_dir, sprintf("seqheads_%d.rds", games[1])))
git <- function(...) tryCatch(system2("git", c("-C", shQuote(root), ...), stdout = TRUE), error = function(e) NA_character_)
pkgs <- c("torch", "data.table", "jsonlite", "nnet", "glmnet", "digest")
manifest <- list(
  release_id = RELEASE_ID,
  frozen = format(Sys.time(), "%Y-%m-%d %H:%M %Z"),
  description = paste("Live screen-coverage transformer since 2026-12-05: the 0.8 s screen-spot model of live_2026-12-01_short, retrained",
                      "with in-game tendencies that count only screens from the defense's earlier possessions (62_prior_tendencies.R),",
                      "blended over both court orientations within 1 ft of the middle"),
  promoted_by = "owner, 2026-12-05, a change of rule (same-possession screens leave the in-game tendencies)",
  promotion_script = "screen_coverage/01_scripts/66_promote_prior.R",
  blend = o1$blend,
  tendencies = o1$tendencies,
  spot = SPOT_VERSION,
  past_only_test = sprintf("screen_coverage/03_outputs/past_only_test/past_only_test_episodes_%s.csv", RUN),
  training_invocation = paste("Rscript screen_coverage/01_scripts/03_train_transformer.R --fold=<game> --data=episodes_v2 --personnel",
                              "--positions=hard --pos-into=switch --memory=no --seeds=1,2,3,4 --pairs --motion=trailing --drop=turn --spot",
                              "--tendencies=prior --spacing=5 --moments=5 --out-dir=<dir>"),
  comparison_models = list(one_moment_transformer = "02_cache/nohist_2026-12-05/tf (03_train_transformer.R --history=none --tendencies=prior, 64_blend_run.R)",
                           one_moment_logistic = "02_cache/episodes_v2/logistic_nohist.rds (63_logistic_nohist.R)"),
  previous_release = "live_2026-12-01_short",
  commit = git("rev-parse", "HEAD"),
  uncommitted = git("status", "--short"),
  r_version = R.version.string,
  packages = as.list(vapply(pkgs, function(p) as.character(packageVersion(p)), "")),
  rules = list(past_only = PAST_ONLY_RULES, episodes = RW$episode_rules, pairs = PAIR_VERSION, motion = TRAIL_VERSION, spot = SPOT_VERSION,
               tendencies = SO_FAR_PRIOR_VERSION),
  labels = RW$calls,
  history = list(steps = o1$k_steps, step_frames = o1$episodes$data$spacing, velocity_frames = TRAIL_VLAG, accel_frames = TRAIL_ALAG,
                 stored_offsets_frames = range(SQ$base_offs)),
  features = o1$norm$feats,
  dropped_features = "turn",
  mirrored_features = SQ$flip,
  masked_features = as.list(SQ$masked),
  context = o1$episodes$data$ctx_cols,
  switch_part_inputs = o1$switch_part$inputs,
  stopping = o1$stopping,
  window_curves = WINDOW_CURVES,
  cohort = list(episode_screens = nrow(RW$P), episode_rows = nrow(X), site_screens = nrow(L$P), site_rows = nrow(L$X), games = games),
  folds = folds,
  repro_probabilities = repro,
  files = files[, .(path, release_path, bytes, sha256)]
)
json <- jsonlite::toJSON(manifest, auto_unbox = TRUE, pretty = TRUE, digits = NA)
writeLines(json, file.path(out_dir, "manifest.json"))
fwrite(files, file.path(out_dir, "files.csv"))
if (!file.exists(manifest_path)) {
  writeLines(json, manifest_path)
  Sys.chmod(manifest_path, "0444")
}
cat("Release", RELEASE_ID, "frozen and checked:", nrow(files), "files, largest rerun difference",
    format(max(repro$max_abs_diff), digits = 3), "\n")
