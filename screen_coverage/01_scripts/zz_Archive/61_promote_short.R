## ═════════════════════════════════════════════════════════════════════════════
# Screen coverage, step 61: make the screen-spot model with a 0.8 s history live, blended over both orientations, and
# freeze it (owner, 2026-12-01).
#   Rscript screen_coverage/01_scripts/61_promote_short.R
#
# The live model since 2026-12-01 is the screen-spot model (58_promote_spot.R) with 5 history moments 0.2 s apart (0.8 s)
# in place of 9 (1.6 s) (docs/project/coverage_experiments.md, "History spacing and length on the screen-spot model"),
# trained as
#   03_train_transformer.R --fold=<game> --data=episodes_v2 --personnel --positions=hard --pos-into=switch
#     --memory=no --seeds=1,2,3,4 --pairs --motion=trailing --drop=turn --spot
#     --spacing=5 --moments=5 --out-dir=02_cache/experiments/coverage_product/b2_trailing_noturn_spot_sp5_m5_s1-4
# With 8 random starts on each side it beat the 1.6 s history on the main curve by 0.006 (0.001 to 0.012), passing the
# rule set before training, and its pick-frame move is the same size as the 1.6 s model's (60_pick_frame_move.R). The
# owner chose to promote it. Starts 1-4 ship, as live always has (4 networks per game).
#
#   1. Keeps the outgoing live folds (screen-spot networks, 1.6 s, blended) in 02_cache/v2_spot_2026-11-30/tf/
#      (SEQ_SPOT_DIR). They are also frozen as release live_2026-11-30_spot.
#   2. Copies the 0.8 s networks into 02_cache/tf/ and writes tf/seqheads_<game>.rds like 52_promote_noturn.R,
#      with every forecast (episode rows, site rows, validation rows, heads, attention) blended over both court
#      orientations like 56_promote_blend.R (BLEND_TAU = 1 ft). It first checks that choosing the mirror rule's side
#      gives the run's saved forecasts.
#   3. Reruns 06_export_live.R, 44_export_cues.R and 45_export_scout.R.
#   4. Freezes release live_2026-12-01_short and reruns the blend from the release copies.
#
# Needs 42_test_past_only_episodes.R --run=b2_trailing_noturn_spot_sp5_m5_s1-4 to have passed (its CSV is checked). Writes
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
source(file.path(root, "screen_coverage", "01_scripts", "R", "screen_spot.R"))
source(file.path(root, "screen_coverage", "01_scripts", "R", "seq_transformer.R"))
source(file.path(root, "screen_coverage", "01_scripts", "R", "window_weights.R"))
torch_set_num_threads(8L)
cache_dir <- file.path(root, "screen_coverage", "02_cache")
ep_dir <- file.path(cache_dir, "episodes_v2")
RUN <- "b2_trailing_noturn_spot_sp5_m5_s1-4"
CACHE <- "sequences_pairs_trailing_spot.rds"
src_dir <- file.path(cache_dir, "experiments", "coverage_product", RUN)
tf_dir <- file.path(cache_dir, "tf")
snap_dir <- do.call(file.path, c(list(root), SEQ_SPOT_DIR))
RELEASE_ID <- LIVE_RELEASE
stopifnot(identical(RELEASE_ID, "live_2026-12-01_short"), identical(BLEND_TAU, 1))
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
SQ <- readRDS(file.path(ep_dir, CACHE))
POSE <- readRDS(file.path(ep_dir, "positions.rds"))
games <- sort(unique(L$X$game_id))
stopifnot(identical(L$rules, PAST_ONLY_RULES), identical(RW$rules, PAST_ONLY_RULES), identical(SQ$screen_ids, RW$P$id),
          identical(SQ$motion, "trailing"), identical(SQ$motion_version, TRAIL_VERSION), identical(SQ$spot_version, SPOT_VERSION))
key_L <- L$X[, paste(id, off)]
key_E <- RW$X[, paste(id, off)]
X <- RW$X
NS <- dim(SQ$base)[1]
flat <- matrix(SQ$base, nrow = NS * dim(SQ$base)[2])
yi <- match("y", SQ$feats)





## ═════════════════════════════════════════════════════════════════════════════
## 01 - KEEP THE MODEL BEING REPLACED ------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

if (!dir.exists(snap_dir)) {
  old <- list.files(tf_dir, "^seqheads_[0-9]+(_seed[0-9]+[.]pt|[.]rds)$", full.names = TRUE)
  stopifnot(length(old) == 50L)
  o1 <- readRDS(file.path(tf_dir, sprintf("seqheads_%d.rds", games[1])))
  if (is.null(o1$blend) || !endsWith(o1$promoted_from, "b2_trailing_noturn_spot_s1-4")) stop("02_cache/tf/ does not hold the blended screen-spot model")
  dir.create(snap_dir, recursive = TRUE)
  stopifnot(all(file.copy(old, snap_dir)))
  for (f in list.files(snap_dir, "^seqheads_[0-9]+[.]rds$", full.names = TRUE)) {
    o <- readRDS(f)
    o$nets <- file.path(snap_dir, basename(o$nets))
    saveRDS(o, f)
  }
  cat("Outgoing live model (blended screen-spot, 1.6 s) kept in", snap_dir, "\n")
}
stopifnot(length(list.files(snap_dir, "^seqheads_[0-9]+[.]rds$")) == 10L)





## ═════════════════════════════════════════════════════════════════════════════
## 02 - BOTH ORIENTATIONS, THE BLEND AND THE NEW FOLDS -------------------------
## ═════════════════════════════════════════════════════════════════════════════

#' Joint probabilities, head probabilities and screen-four attention for rows r of fold file o, read as turned (no
#' mirroring) and mirrored, each averaged over the four networks (as 56_promote_blend.R).
both_sides <- function(o, nets, r, g) {
  keep <- match(o$norm$feats, SQ$feats)
  stopifnot(!anyNA(keep))
  fk <- match(intersect(SQ$flip, o$norm$feats), o$norm$feats)
  pa <- POSE$pos[[as.character(g)]]
  one <- function(rr, mirror) {
    h <- seq_history(flat, NS, X$idx[rr], X$off[rr], o$k_steps, SQ$base_offs, SQ$step, SQ$feats, character(0))[, , , keep, drop = FALSE]
    if (mirror) for (f in fk) h[, , , f] <- -h[, , , f]
    xt <- standardise_history(h, o$norm)
    ct <- torch_tensor(scale(SQ$ctx[rr, , drop = FALSE], o$norm$cmu, o$norm$csd))
    sw <- torch_tensor(do.call(cbind, lapply(1:4, function(s) pa[X$idx[rr], s, , drop = TRUE])))
    per <- lapply(nets, function(n) {
      out <- with_no_grad(n(xt, ct, sw, return_attention = TRUE))
      w <- as_array(out$attention[[length(out$attention)]])
      list(prob = as_array(joint_logp(out$logits)$exp()), heads = as_array(torch_sigmoid(out$logits)),
           att = apply(w[, , 1:4, , drop = FALSE], c(1, 4), mean))
    })
    lapply(setNames(nm = c("prob", "heads", "att")), function(k) Reduce(`+`, lapply(per, `[[`, k)) / length(per))
  }
  chunks <- split(r, ceiling(seq_along(r) / 2000))
  side <- function(mirror) {
    parts <- lapply(chunks, one, mirror = mirror)
    lapply(setNames(nm = c("prob", "heads", "att")), function(k) do.call(rbind, lapply(parts, `[[`, k)))
  }
  list(turned = side(FALSE), mirrored = side(TRUE),
       scr_y = SQ$base[cbind(X$idx[r], match(X$off[r], SQ$base_offs), 2L, yi)])
}
#' The blend of both sides, or (pick = TRUE) the side the mirror rule picks, for checking against saved forecasts.
combine <- function(b, pick = FALSE) {
  w <- if (pick) as.numeric(b$scr_y >= 0) else orientation_weight(b$scr_y)
  lapply(setNames(nm = c("prob", "heads", "att")), function(k) b$turned[[k]] * w + b$mirrored[[k]] * (1 - w))
}

checks <- list()
for (g in games) {
  o <- readRDS(file.path(src_dir, sprintf("seqheads_%d.rds", g)))
  p <- o$personnel
  stopifnot(identical(o$rules, PAST_ONLY_RULES), identical(o$screen_ids, RW$P$id), identical(o$data$name, "episodes_v2"),
            identical(o$data$episode_rules, RW$episode_rules), isTRUE(o$data$pairs), identical(o$data$motion, "trailing"),
            identical(o$data$dropped_feats, "turn"), identical(o$data$spot_version, SPOT_VERSION), identical(o$data$cache, CACHE),
            identical(o$data$mirror, "now"), identical(o$norm$feats, setdiff(SQ$feats, "turn")), p$positions == "hard",
            p$pos_into == "switch", !p$memory, identical(o$best$seed, 1:4),
            o$data$spacing == SQ$step, o$k_steps == 5L, o$data$moments == 5L)
  nets_src <- file.path(src_dir, basename(o$nets))
  nets <- lapply(nets_src, torch_load)
  for (n in nets) n$eval()
  be <- both_sides(o, nets, o$rows, g)
  bv <- both_sides(o, nets, o$val_rows, g)
  pe <- combine(be, pick = TRUE)
  pv <- combine(bv, pick = TRUE)
  chk <- data.table(test_game = g, episode_rows = length(o$rows), val_rows = length(o$val_rows),
                    prob_diff = max(abs(pe$prob - o$prob)), heads_diff = max(abs(pe$heads - o$heads)),
                    att_diff = max(abs(pe$att - o$att)), val_diff = max(abs(pv$prob - o$val_prob)),
                    rows_near_middle = sum(abs(be$scr_y) < BLEND_TAU))
  checks[[length(checks) + 1]] <- chk
  if (chk$prob_diff > TOL || chk$heads_diff > TOL || chk$att_diff > TOL || chk$val_diff > TOL) {
    print(chk)
    stop("Choosing the mirror rule's side does not give the run's saved forecasts in fold ", g)
  }
  ne <- combine(be)
  nv <- combine(bv)
  nets_to <- file.path(tf_dir, sprintf("seqheads_%d_seed%d.pt", g, 1:4))
  stopifnot(all(file.copy(nets_src, nets_to, overwrite = TRUE)))
  # The held-out rows of logistic_per_frame.rds for this game, in its order, matched to the run's rows by screen and frame.
  rows <- which(L$X$game_id == g)
  m <- match(key_L[rows], key_E[o$rows])
  stopifnot(!anyNA(m))
  vk <- match(key_E[o$val_rows], key_L)
  blend <- list(tau_ft = BLEND_TAU, weight = "0.5 + y / (2 tau) on the as-turned read, held in [0, 1]",
                y = "the screener's own y at the prediction frame", chosen_by = "55_orientation_blend.R",
                unblended_folds = src_dir)
  saved <- list(variant = "seqheads", test_game = g, val_game = o$val_game, rows = rows, prob = ne$prob[m, , drop = FALSE],
                heads = ne$heads[m, , drop = FALSE], att = ne$att[m, , drop = FALSE], curves = o$curves, best = o$best,
                seconds = o$seconds, nets = nets_to, norm = o$norm, k_steps = o$k_steps, rules = PAST_ONLY_RULES,
                screen_ids = L$P$id, stopping = o$stopping, val_rows = vk[!is.na(vk)],
                val_prob = nv$prob[!is.na(vk), , drop = FALSE], promoted_from = src_dir, personnel = p,
                switch_part = list(inputs = p$sw_cols, positions = "hard", source = "28_fold_positions.R"), blend = blend,
                episodes = list(rows = o$rows, prob = ne$prob, heads = ne$heads, att = ne$att, val_rows = o$val_rows,
                                val_prob = nv$prob, screen_ids = o$screen_ids, data = o$data,
                                inputs = paste0("02_cache/episodes_v2/ (rows.rds, ", CACHE, " without turn, positions.rds)")))
  stopifnot(all(abs(rowSums(saved$episodes$prob) - 1) < 1e-5))
  saveRDS(saved, file.path(tf_dir, sprintf("seqheads_%d.rds", g)))
  cat(sprintf("fold %d promoted and blended · best epochs %s · %d site rows · %d episode rows (%d within %g ft of the middle)\n",
              g, paste(o$best$epoch, collapse = "/"), length(rows), length(o$rows), chk$rows_near_middle, BLEND_TAU))
}
checks <- rbindlist(checks)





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
                       c("rows.rds", "sequences.rds", "sequences_pairs.rds", "sequences_pairs_trailing.rds", CACHE,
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

# Rerun the blend from the release copies on every fold's episode rows.
repro <- rbindlist(lapply(games, function(g) {
  o <- readRDS(file.path(rel_dir, "tf", sprintf("seqheads_%d.rds", g)))
  e <- o$episodes
  nets <- lapply(file.path(rel_dir, "tf", basename(o$nets)), torch_load)
  for (n in nets) n$eval()
  pr <- combine(both_sides(o, nets, e$rows, g))$prob
  d <- abs(pr - e$prob)
  ds <- max(abs(o$prob - e$prob[match(key_L[o$rows], key_E[e$rows]), ]))
  cat(sprintf("fold %d: %d episode rows, largest rerun difference %.2e, site rows %.2e\n", g, nrow(d), max(d), ds))
  data.table(test_game = g, rows = nrow(d), site_rows = length(o$rows), max_abs_diff = max(d), mean_abs_diff = mean(d),
             site_rows_max_diff = ds, row_sums_ok = all(abs(rowSums(pr) - 1) < 1e-5))
}))
repro <- merge(repro, checks[, .(test_game, unblended_check_max = pmax(prob_diff, heads_diff, att_diff, val_diff), rows_near_middle)],
               by = "test_game")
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
  description = paste("Live screen-coverage transformer since 2026-12-01: a 0.8 s history (5 moments 0.2 s apart), trailing B2 without turn plus the screen-set",
                      "channels of R/screen_spot.R (SkillCorner's pick frame taken as when the screen was set; level,",
                      "position and pair channels from the screen spot after it; highest and lowest level since it; depth",
                      "against the handler; level hold frozen at it), blended over both court orientations within 1 ft of the middle"),
  promoted_by = "owner, 2026-12-01, after it beat the 1.6 s history with 8 starts each (main curve -0.006, -0.012 to -0.001) and its pick-frame move matched",
  promotion_script = "screen_coverage/01_scripts/61_promote_short.R",
  blend = o1$blend,
  spot = SPOT_VERSION,
  past_only_test = sprintf("screen_coverage/03_outputs/past_only_test/past_only_test_episodes_%s.csv", RUN),
  training_invocation = paste("Rscript screen_coverage/01_scripts/03_train_transformer.R --fold=<game> --data=episodes_v2 --personnel",
                              "--positions=hard --pos-into=switch --memory=no --seeds=1,2,3,4 --pairs --motion=trailing --drop=turn --spot --spacing=5 --moments=5 --out-dir=<dir>"),
  previous_release = "live_2026-11-30_spot",
  commit = git("rev-parse", "HEAD"),
  uncommitted = git("status", "--short"),
  r_version = R.version.string,
  packages = as.list(vapply(pkgs, function(p) as.character(packageVersion(p)), "")),
  rules = list(past_only = PAST_ONLY_RULES, episodes = RW$episode_rules, pairs = PAIR_VERSION, motion = TRAIL_VERSION, spot = SPOT_VERSION),
  labels = RW$calls,
  history = list(steps = o1$k_steps, step_frames = SQ$step, velocity_frames = TRAIL_VLAG, accel_frames = TRAIL_ALAG,
                 stored_offsets_frames = range(SQ$base_offs)),
  features = o1$norm$feats,
  dropped_features = "turn",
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
