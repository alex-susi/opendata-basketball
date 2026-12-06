## ═════════════════════════════════════════════════════════════════════════════
# Screen coverage, step 56: put the orientation blend live and freeze it as a release (owner, 2026-11-29).
#   Rscript screen_coverage/01_scripts/56_promote_blend.R
#
# The live networks stay as they are (trailing B2 without turn, release live_2026-11-29_noturn). What changes is how
# they are read. Live mirrored every history so the screener sat on the y >= 0 side at the prediction frame, and the
# read jumped on the frame he crossed the middle of the floor. Now each row is read twice, as turned for the attack
# and mirrored, and the two forecasts are blended with weight orientation_weight(y) on the as-turned one
# (R/predictions.R, BLEND_TAU = 1 ft, y = the screener's own y at the prediction frame). Beyond 1 ft from the middle
# this is exactly the old read. 55_orientation_blend.R chose 1 ft by the rule set before running and found it
# slightly better than live in every window (main curve -0.0009, -0.0015 to -0.0004).
#
#   1. Keeps the outgoing live folds in 02_cache/v2_noturn_2026-11-29/tf/ (SEQ_NOTURN_DIR).
#   2. Reruns each fold's four networks in both orientations on every episode row and validation row, checks that
#      choosing the side the mirror rule chose gives the saved forecasts, and writes tf/seqheads_<game>.rds with the
#      blended joint probabilities, head probabilities and attention (each the same weighted average of the two
#      orientations), with the blend settings under `blend`.
#   3. Reruns 06_export_live.R, 44_export_cues.R and 45_export_scout.R.
#   4. Freezes release live_2026-11-29_blend like 52_promote_noturn.R and reruns the blend from the release copies.
#
# Past-only · the networks passed 42_test_past_only_episodes.R (199 of 199) when they went live. The blend weight
# reads only the screener's y at the prediction frame, which the networks already read, so nothing new enters.
# Writes screen_coverage/03_outputs/releases/<id>/ (manifest.json, files.csv, folds.csv, repro_probabilities.csv).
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
torch_set_num_threads(8L)
cache_dir <- file.path(root, "screen_coverage", "02_cache")
ep_dir <- file.path(cache_dir, "episodes_v2")
tf_dir <- file.path(cache_dir, "tf")
snap_dir <- do.call(file.path, c(list(root), SEQ_NOTURN_DIR))
RELEASE_ID <- LIVE_RELEASE
stopifnot(identical(RELEASE_ID, "live_2026-11-29_blend"), identical(BLEND_TAU, 1))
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

# The blend must have passed its rule at the width being put live.
ver <- fread(file.path(root, "screen_coverage", "03_outputs", "orientation_blend", "verdict.csv"))
stopifnot(isTRUE(ver[model == paste0("tau_", BLEND_TAU)]$can_replace))
cat("Orientation blend at", BLEND_TAU, "ft passed its rule\n")

L <- readRDS(file.path(cache_dir, "logistic_per_frame.rds"))
RW <- readRDS(file.path(ep_dir, "rows.rds"))
SQ <- readRDS(file.path(ep_dir, "sequences_pairs_trailing.rds"))
POSE <- readRDS(file.path(ep_dir, "positions.rds"))
games <- sort(unique(L$X$game_id))
stopifnot(identical(L$rules, PAST_ONLY_RULES), identical(RW$rules, PAST_ONLY_RULES), identical(SQ$screen_ids, RW$P$id),
          identical(SQ$motion, "trailing"), identical(SQ$motion_version, TRAIL_VERSION))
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
  if (!endsWith(o1$promoted_from, "b2_trailing_noturn_s1-4") || !is.null(o1$blend)) stop("02_cache/tf/ does not hold the unblended no-turn model")
  dir.create(snap_dir, recursive = TRUE)
  stopifnot(all(file.copy(old, snap_dir)))
  for (f in list.files(snap_dir, "^seqheads_[0-9]+[.]rds$", full.names = TRUE)) {
    o <- readRDS(f)
    o$nets <- file.path(snap_dir, basename(o$nets))
    saveRDS(o, f)
  }
  cat("Outgoing live model (one orientation per frame) kept in", snap_dir, "\n")
}
stopifnot(length(list.files(snap_dir, "^seqheads_[0-9]+[.]rds$")) == 10L)





## ═════════════════════════════════════════════════════════════════════════════
## 02 - BOTH ORIENTATIONS AND THE BLEND ----------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

#' Joint probabilities, head probabilities and screen-four attention for rows r of fold file o, read as turned (no
#' mirroring) and mirrored, each averaged over the four networks like 03_train_transformer.R.
both_sides <- function(o, nets, r, g) {
  keep <- match(o$norm$feats, SQ$feats)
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
  o <- readRDS(file.path(snap_dir, sprintf("seqheads_%d.rds", g)))
  e <- o$episodes
  nets <- lapply(o$nets, torch_load)
  for (n in nets) n$eval()
  be <- both_sides(o, nets, e$rows, g)
  bv <- both_sides(o, nets, e$val_rows, g)
  pe <- combine(be, pick = TRUE)
  pv <- combine(bv, pick = TRUE)
  chk <- data.table(test_game = g, episode_rows = length(e$rows), val_rows = length(e$val_rows),
                    prob_diff = max(abs(pe$prob - e$prob)), heads_diff = max(abs(pe$heads - e$heads)),
                    att_diff = max(abs(pe$att - e$att)), val_diff = max(abs(pv$prob - e$val_prob)),
                    rows_near_middle = sum(abs(be$scr_y) < BLEND_TAU))
  checks[[length(checks) + 1]] <- chk
  if (chk$prob_diff > TOL || chk$heads_diff > TOL || chk$att_diff > TOL || chk$val_diff > TOL) {
    print(chk)
    stop("Choosing the mirror rule's side does not give the saved forecasts in fold ", g)
  }
  ne <- combine(be)
  nv <- combine(bv)
  # Site rows (logistic_per_frame.rds order) taken from the episode rows by screen and frame, as 52 did.
  m <- match(key_L[o$rows], key_E[e$rows])
  stopifnot(!anyNA(m))
  vk <- match(key_E[e$val_rows], key_L)
  saved <- o
  saved$nets <- file.path(tf_dir, basename(o$nets))
  saved$prob <- ne$prob[m, , drop = FALSE]
  saved$heads <- ne$heads[m, , drop = FALSE]
  saved$att <- ne$att[m, , drop = FALSE]
  saved$val_rows <- vk[!is.na(vk)]
  saved$val_prob <- nv$prob[!is.na(vk), , drop = FALSE]
  saved$episodes$prob <- ne$prob
  saved$episodes$heads <- ne$heads
  saved$episodes$att <- ne$att
  saved$episodes$val_prob <- nv$prob
  saved$blend <- list(tau_ft = BLEND_TAU, weight = "0.5 + y / (2 tau) on the as-turned read, held in [0, 1]",
                      y = "the screener's own y at the prediction frame", chosen_by = "55_orientation_blend.R",
                      networks_from = o$promoted_from, unblended_folds = snap_dir)
  stopifnot(all(file.exists(saved$nets)), all(abs(rowSums(saved$episodes$prob) - 1) < 1e-5))
  saveRDS(saved, file.path(tf_dir, sprintf("seqheads_%d.rds", g)))
  cat(sprintf("fold %d blended · %d episode rows (%d within %g ft of the middle) · largest change %.3f\n", g,
              length(e$rows), chk$rows_near_middle, BLEND_TAU, max(abs(ne$prob - e$prob))))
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

# Rerun the blend from the release copies on every fold's episode rows.
repro <- rbindlist(lapply(games, function(g) {
  o <- readRDS(file.path(rel_dir, "tf", sprintf("seqheads_%d.rds", g)))
  e <- o$episodes
  nets <- lapply(file.path(rel_dir, "tf", basename(o$nets)), torch_load)
  for (n in nets) n$eval()
  p <- combine(both_sides(o, nets, e$rows, g))$prob
  d <- abs(p - e$prob)
  ds <- max(abs(o$prob - e$prob[match(key_L[o$rows], key_E[e$rows]), ]))
  cat(sprintf("fold %d: %d episode rows, largest rerun difference %.2e, site rows %.2e\n", g, nrow(d), max(d), ds))
  data.table(test_game = g, rows = nrow(d), site_rows = length(o$rows), max_abs_diff = max(d), mean_abs_diff = mean(d),
             site_rows_max_diff = ds, row_sums_ok = all(abs(rowSums(p) - 1) < 1e-5))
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
  description = paste("Live screen-coverage transformer since 2026-11-29 (late night): the networks of release",
                      "live_2026-11-29_noturn, each row read as turned for the attack and mirrored, the two forecasts",
                      "blended by the screener's distance from the middle (exactly the old read beyond 1 ft)"),
  promoted_by = "owner, 2026-11-29, after the 1 ft blend passed its rule (55_orientation_blend.R)",
  promotion_script = "screen_coverage/01_scripts/56_promote_blend.R",
  blend = o1$blend,
  past_only_test = "screen_coverage/03_outputs/past_only_test/past_only_test_episodes_b2_trailing_noturn_s1-4.csv (networks); the blend weight reads the screener's y at the prediction frame, already an input",
  previous_release = "live_2026-11-29_noturn",
  commit = git("rev-parse", "HEAD"),
  uncommitted = git("status", "--short"),
  r_version = R.version.string,
  packages = as.list(vapply(pkgs, function(p) as.character(packageVersion(p)), "")),
  rules = list(past_only = PAST_ONLY_RULES, episodes = RW$episode_rules, pairs = PAIR_VERSION, motion = TRAIL_VERSION),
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
