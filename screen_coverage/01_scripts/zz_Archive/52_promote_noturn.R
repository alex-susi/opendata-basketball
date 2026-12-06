## ═════════════════════════════════════════════════════════════════════════════
# Screen coverage, step 52: make trailing B2 without turn the live model and freeze it as a release (owner, 2026-11-29).
#   Rscript screen_coverage/01_scripts/52_promote_noturn.R
#
# The live model since 2026-11-29 is trailing B2 without turn (docs/project/coverage_experiments.md, "Trailing B2
# without turn"): trailing B2 with the change-of-direction input left out of every history moment, 29 player inputs
# in place of 30. It was trained as
#   03_train_transformer.R --fold=<game> --data=episodes_v2 --personnel --positions=hard --pos-into=switch
#     --memory=no --seeds=1,2,3,4 --pairs --motion=trailing --drop=turn
#     --out-dir=02_cache/experiments/coverage_product/b2_trailing_noturn_s1-4
# It matched trailing B2 in every window by the rule set before training (main curve -0.001, -0.009 to +0.007) and
# passed all five frozen promotion conditions against matched. The owner chose it for the same accuracy with one
# input fewer.
#
#   1. Keeps the outgoing live folds (trailing B2, 02_cache/tf/) in 02_cache/v2_trailing_2026-11-28/tf/
#      (SEQ_TRAIL_DIR). They are also frozen as release live_2026-11-28_trailing.
#   2. Copies the no-turn networks into 02_cache/tf/ and writes tf/seqheads_<game>.rds in the same form as
#      47_promote_trailing.R: held-out probabilities on the rows of logistic_per_frame.rds, with the full episode-row
#      forecasts under `episodes`.
#   3. Reruns 06_export_live.R (forecasts), 44_export_cues.R (observed cues, unchanged trailing measurements) and
#      45_export_scout.R (Scout tab), so the site reads the new model.
#   4. Freezes release live_2026-11-29_noturn like 47_promote_trailing.R: copies the fold files, networks, episode
#      caches and site files into 02_cache/releases/<id>/ read-only, reruns every fold's four networks on all its
#      episode rows from the trailing cache with turn left out and compares them with the saved probabilities, and
#      writes the manifest.
#
# Needs 42_test_past_only_episodes.R --run=b2_trailing_noturn_s1-4 to have passed (its CSV is checked). Writes
# screen_coverage/03_outputs/releases/<id>/ (manifest.json, files.csv, folds.csv, repro_probabilities.csv).
## ═════════════════════════════════════════════════════════════════════════════

source_root <- function() {
  args <- commandArgs(FALSE)
  script <- sub("^--file=", "", grep("^--file=", args, value = TRUE))
  normalizePath(file.path(dirname(normalizePath(script)), "..", "..", ".."), winslash = "/")
}
root <- source_root()
suppressPackageStartupMessages(library(data.table))
source(file.path(root, "screen_coverage", "01_scripts", "R", "predictions.R"))
source(file.path(root, "screen_coverage", "01_scripts", "R", "past_only.R"))
source(file.path(root, "screen_coverage", "01_scripts", "R", "episode_eligibility.R"))
source(file.path(root, "screen_coverage", "01_scripts", "R", "pair_geometry.R"))
source(file.path(root, "screen_coverage", "01_scripts", "R", "seq_transformer.R"))
source(file.path(root, "screen_coverage", "01_scripts", "R", "window_weights.R"))
torch_set_num_threads(4L)
cache_dir <- file.path(root, "screen_coverage", "02_cache")
ep_dir <- file.path(cache_dir, "episodes_v2")
RUN <- "b2_trailing_noturn_s1-4"
DROPPED <- "turn"
src_dir <- file.path(cache_dir, "experiments", "coverage_product", RUN)
tf_dir <- file.path(cache_dir, "tf")
snap_dir <- do.call(file.path, c(list(root), SEQ_TRAIL_DIR))
RELEASE_ID <- LIVE_RELEASE
stopifnot(identical(RELEASE_ID, "live_2026-11-29_noturn"))
rel_dir <- file.path(cache_dir, "releases", RELEASE_ID)
out_dir <- file.path(root, "screen_coverage", "03_outputs", "releases", RELEASE_ID)
dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)
TOL <- 1e-6
rscript <- file.path(R.home("bin"), "Rscript")
sha256 <- function(path) digest::digest(file = path, algo = "sha256")
run_step <- function(script) {
  st <- system2(rscript, shQuote(file.path(root, "screen_coverage", "01_scripts", script)))
  if (st != 0) stop(script, " failed")
}

# The past-only test of the networks being promoted must have passed.
pot <- fread(file.path(root, "screen_coverage", "03_outputs", "past_only_test", sprintf("past_only_test_episodes_%s.csv", RUN)))
must <- c("matches_cache_logistic", "matches_cache_transformer", "future_scrambled_inputs_same_logistic",
          "future_scrambled_inputs_same_transformer", "future_scrambled_prediction_same_logistic",
          "future_scrambled_prediction_same_transformer", "control_scrambling_now_changes_inputs")
stopifnot(all(as.matrix(pot[, ..must])), all(pot$control_scrambling_now_changes_pairs, na.rm = TRUE), !any(pot$new_lookup_sees_future))
cat("Past-only test of", RUN, "passed on", nrow(pot), "rows\n")

L <- readRDS(file.path(cache_dir, "logistic_per_frame.rds"))
RW <- readRDS(file.path(ep_dir, "rows.rds"))
SQ <- readRDS(file.path(ep_dir, "sequences_pairs_trailing.rds"))
POSE <- readRDS(file.path(ep_dir, "positions.rds"))
games <- sort(unique(L$X$game_id))
stopifnot(identical(L$rules, PAST_ONLY_RULES), identical(RW$rules, PAST_ONLY_RULES), identical(SQ$screen_ids, RW$P$id),
          identical(SQ$motion, "trailing"), identical(SQ$motion_version, TRAIL_VERSION))
key_L <- L$X[, paste(id, off)]
key_E <- RW$X[, paste(id, off)]





## ═════════════════════════════════════════════════════════════════════════════
## 01 - KEEP THE MODEL BEING REPLACED ------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

# The outgoing live folds (trailing B2), copied once. A rerun of this script finds them in place and leaves them alone.
if (!dir.exists(snap_dir)) {
  old <- list.files(tf_dir, "^seqheads_[0-9]+(_seed[0-9]+[.]pt|[.]rds)$", full.names = TRUE)
  stopifnot(length(old) == 50L)
  o1 <- readRDS(file.path(tf_dir, sprintf("seqheads_%d.rds", games[1])))
  if (!endsWith(o1$promoted_from, "b2_trailing_s1-4")) stop("02_cache/tf/ does not hold trailing B2: nothing kept or promoted")
  dir.create(snap_dir, recursive = TRUE)
  stopifnot(all(file.copy(old, snap_dir)))
  for (f in list.files(snap_dir, "^seqheads_[0-9]+[.]rds$", full.names = TRUE)) {
    o <- readRDS(f)
    stopifnot(!is.null(o$episodes), isTRUE(o$episodes$data$pairs), identical(o$episodes$data$motion, "trailing"), identical(o$norm$feats, SQ$feats))
    o$nets <- file.path(snap_dir, basename(o$nets))
    saveRDS(o, f)
  }
  cat("Outgoing live model (trailing B2) kept in", snap_dir, "\n")
}
stopifnot(length(list.files(snap_dir, "^seqheads_[0-9]+[.]rds$")) == 10L)





## ═════════════════════════════════════════════════════════════════════════════
## 02 - PROMOTE TRAILING B2 WITHOUT TURN --------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

for (g in games) {
  o <- readRDS(file.path(src_dir, sprintf("seqheads_%d.rds", g)))
  p <- o$personnel
  stopifnot(identical(o$rules, PAST_ONLY_RULES), identical(o$screen_ids, RW$P$id), identical(o$data$name, "episodes_v2"),
            identical(o$data$episode_rules, RW$episode_rules), isTRUE(o$data$pairs), !isTRUE(o$data$dep_show),
            identical(o$data$order, "time_first"), identical(o$data$motion, "trailing"),
            identical(o$data$motion_version, TRAIL_VERSION), identical(o$data$dropped_feats, DROPPED),
            identical(o$norm$feats, setdiff(SQ$feats, DROPPED)), p$positions == "hard",
            p$pos_into == "switch", !p$memory, identical(o$best$seed, 1:4))
  nets <- file.path(tf_dir, sprintf("seqheads_%d_seed%d.pt", g, 1:4))
  stopifnot(all(file.copy(file.path(src_dir, basename(o$nets)), nets, overwrite = TRUE)))
  # The held-out rows of logistic_per_frame.rds for this game, in its order, matched to the run's rows by screen and frame.
  rows <- which(L$X$game_id == g)
  m <- match(key_L[rows], key_E[o$rows])
  stopifnot(!anyNA(m))
  vk <- match(key_E[o$val_rows], key_L)
  saved <- list(variant = "seqheads", test_game = g, val_game = o$val_game, rows = rows, prob = o$prob[m, , drop = FALSE],
                heads = o$heads[m, , drop = FALSE], att = o$att[m, , drop = FALSE], curves = o$curves, best = o$best,
                seconds = o$seconds, nets = nets, norm = o$norm, k_steps = o$k_steps, rules = PAST_ONLY_RULES,
                screen_ids = L$P$id, stopping = o$stopping, val_rows = vk[!is.na(vk)],
                val_prob = o$val_prob[!is.na(vk), , drop = FALSE], promoted_from = src_dir, personnel = p,
                switch_part = list(inputs = p$sw_cols, positions = "hard", source = "28_fold_positions.R"),
                episodes = list(rows = o$rows, prob = o$prob, heads = o$heads, att = o$att, val_rows = o$val_rows,
                                val_prob = o$val_prob, screen_ids = o$screen_ids, data = o$data,
                                inputs = "02_cache/episodes_v2/ (rows.rds, sequences_pairs_trailing.rds without turn, positions.rds)"))
  saveRDS(saved, file.path(tf_dir, sprintf("seqheads_%d.rds", g)))
  cat(sprintf("fold %d promoted · best epochs %s · %d site rows · %d episode rows\n", g, paste(o$best$epoch, collapse = "/"),
              length(rows), length(o$rows)))
}





## ═════════════════════════════════════════════════════════════════════════════
## 03 - THE SITE FILES ---------------------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

run_step("04_site/01_export_live.R")
run_step("04_site/02_export_cues.R")
run_step("04_site/03_export_scout.R")





## ═════════════════════════════════════════════════════════════════════════════
## 04 - FREEZE THE RELEASE -----------------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

tf_files <- list.files(tf_dir, "^seqheads_[0-9]+(_seed[0-9]+[.]pt|[.]rds)$")
stopifnot(length(tf_files) == 50L)
SITE <- c("coverage_frames.json", "coverage_attention.json", "coverage_cues.json", "coverage_scout.json")
SOURCES <- c(file.path("screen_coverage", "02_cache", "tf", tf_files),
             file.path("screen_coverage", "02_cache", "episodes_v2",
                       c("rows.rds", "sequences.rds", "sequences_pairs.rds", "sequences_pairs_trailing.rds",
                         "positions.rds", "predictions.rds")),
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

# Rerun every fold's four saved networks (from the release copies) on all of its held-out episode rows, reading the
# trailing histories with turn left out.
KEEP <- match(setdiff(SQ$feats, DROPPED), SQ$feats)
NS <- dim(SQ$base)[1]
flat <- matrix(SQ$base, nrow = NS * dim(SQ$base)[2])
X <- RW$X
repro <- rbindlist(lapply(games, function(g) {
  o <- readRDS(file.path(rel_dir, "tf", sprintf("seqheads_%d.rds", g)))
  e <- o$episodes
  nets <- lapply(file.path(rel_dir, "tf", basename(o$nets)), torch_load)
  for (n in nets) n$eval()
  pa <- POSE$pos[[as.character(g)]]
  prob <- do.call(rbind, lapply(split(e$rows, ceiling(seq_along(e$rows) / 2000)), function(r) {
    h <- seq_history(flat, NS, X$idx[r], X$off[r], o$k_steps, SQ$base_offs, SQ$step, SQ$feats, SQ$flip)[, , , KEEP, drop = FALSE]
    xt <- standardise_history(h, o$norm)
    ct <- torch_tensor(scale(SQ$ctx[r, , drop = FALSE], o$norm$cmu, o$norm$csd))
    sw <- torch_tensor(do.call(cbind, lapply(1:4, function(s) pa[X$idx[r], s, , drop = TRUE])))
    Reduce(`+`, lapply(nets, function(n) as_array(with_no_grad(joint_logp(n(xt, ct, sw))$exp())))) / length(nets)
  }))
  d <- abs(prob - e$prob)
  ds <- max(abs(o$prob - e$prob[match(key_L[o$rows], key_E[e$rows]), ]))
  cat(sprintf("fold %d: %d episode rows, largest rerun difference %.2e, site rows %.2e\n", g, nrow(d), max(d), ds))
  data.table(test_game = g, rows = nrow(d), site_rows = length(o$rows), max_abs_diff = max(d), mean_abs_diff = mean(d),
             site_rows_max_diff = ds, row_sums_ok = all(abs(rowSums(prob) - 1) < 1e-5))
}))
fwrite(repro, file.path(out_dir, "repro_probabilities.csv"))
if (any(repro$max_abs_diff > TOL) || any(repro$site_rows_max_diff > 0) || !all(repro$row_sums_ok)) {
  stop("Rerun probabilities differ from the saved ones")
}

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
pkgs <- c("torch", "data.table", "jsonlite", "nnet", "digest")
manifest <- list(
  release_id = RELEASE_ID,
  frozen = format(Sys.time(), "%Y-%m-%d %H:%M %Z"),
  description = paste("Live screen-coverage transformer since 2026-11-29 (trailing B2 without turn): trailing B2 with the",
                      "change-of-direction input left out of every history moment, 29 player inputs. Speeds over 2 frames,",
                      "acceleration against 4 frames back. Main-curve stopping, 4 starts"),
  promoted_by = "owner, 2026-11-29, after it matched trailing B2 in every window and passed all five promotion conditions",
  promotion_script = "screen_coverage/01_scripts/52_promote_noturn.R",
  past_only_test = sprintf("screen_coverage/03_outputs/past_only_test/past_only_test_episodes_%s.csv", RUN),
  training_invocation = paste("Rscript screen_coverage/01_scripts/03_train_transformer.R --fold=<game> --data=episodes_v2 --personnel",
                              "--positions=hard --pos-into=switch --memory=no --seeds=1,2,3,4 --pairs --motion=trailing --drop=turn --out-dir=<dir>"),
  previous_release = "live_2026-11-28_trailing",
  commit = git("rev-parse", "HEAD"),
  uncommitted = git("status", "--short"),
  r_version = R.version.string,
  packages = as.list(vapply(pkgs, function(p) as.character(packageVersion(p)), "")),
  rules = list(past_only = PAST_ONLY_RULES, episodes = RW$episode_rules, pairs = PAIR_VERSION, motion = TRAIL_VERSION),
  labels = RW$calls,
  history = list(steps = o1$k_steps, step_frames = SQ$step, velocity_frames = TRAIL_VLAG, accel_frames = TRAIL_ALAG,
                 stored_offsets_frames = range(SQ$base_offs)),
  features = o1$norm$feats,
  dropped_features = DROPPED,
  mirrored_features = SQ$flip,
  masked_features = as.list(SQ$masked),
  context = colnames(SQ$ctx),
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
