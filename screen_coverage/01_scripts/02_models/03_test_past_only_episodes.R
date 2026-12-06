## ═════════════════════════════════════════════════════════════════════════════
# Screen coverage, 02_models/03: "the future can't change the past" test for networks trained on the episode rows
#   (coverage product plan, 2026-11-28).
#   Rscript screen_coverage/01_scripts/02_models/03_test_past_only_episodes.R [--run=b2_s1-4]
#
# The same test as zz_Archive/05_test_past_only.R, on the episode rows of 01_inputs/07_episode_predictions.R
#   (all 1,496 five-coverage screens,
#   -2 s to +1.5 s) and for a run in 02_cache/experiments/coverage_product/<run>/ trained with
# 02_models/02_train_transformer.R --data=episodes_v2. A run trained with --pairs (B2) also reads the pair channels of
# R/pair_geometry.R, rebuilt here from the raw bundle like every other input.
# A run trained with --spot also reads the screen-set channels of R/screen_spot.R (2026-11-30), rebuilt the same way.
# Before the pick frame they must not depend on where the screen will be,
#   which the scrambled-future check covers for the prediction frames before it.
#
# For three screens per game (re-screens first) and the prediction frames -2, -1, -0.4, 0, +0.48, +1 and +1.52 s,
#   the inputs are rebuilt from the raw bundle twice: as delivered,
#   and after scrambling everything AFTER the prediction frame
#   (later tracking rows moved by up to 12 ft and 30% deleted, later clocks replaced,
#   every coverage not yet readable replaced).
# The test passes when, at every sampled row:
#   1. the rebuilt inputs match the cached ones the run was trained and scored on
#   2. the inputs after scrambling are IDENTICAL to the inputs before (logistic and transformer)
#   3. the predictions after scrambling are identical too, and equal to the cached held-out ones:
#        the one-moment logistic's saved fold fits (02_models/01_logistic_nohist.R,
#        both orientations blended) and the run's saved networks are rerun
# Negative controls show the test can fail: scrambling the prediction frame itself must change the inputs
#   (and the pair channels, where a pair is present), and the old rules (positions filled from later frames,
#   every earlier tag counted in "so far") must change somewhere when the future is scrambled.
#
# Since 2026-12-05 a run trained with --tendencies=prior reads in-game tendencies from the defense's earlier possessions
#   only (01_inputs/11_prior_tendencies.R), as the one-moment logistic always does.
# A further check replaces the coverage of every readable screen in the prediction's own possession:
#   the tendencies the run and the logistic read must not change, while the game-long rule must change somewhere.
#
# Writes screen_coverage/03_outputs/past_only_test/past_only_test_episodes_<run>.csv and stops if any check fails.
## ═════════════════════════════════════════════════════════════════════════════

# Packages, and the repository root three folders above this script
suppressPackageStartupMessages(library(data.table))
args <- commandArgs(FALSE)
script <- sub("^--file=", "", grep("^--file=", args, value = TRUE))
root <- normalizePath(file.path(dirname(normalizePath(script)), "..", "..", ".."), winslash = "/")

# Helpers, with one torch thread
source(file.path(root, "screen_coverage", "01_scripts", "R", "past_only.R"))
source(file.path(root, "screen_coverage", "01_scripts", "R", "episode_eligibility.R"))
source(file.path(root, "screen_coverage", "01_scripts", "R", "pair_geometry.R"))
source(file.path(root, "screen_coverage", "01_scripts", "R", "screen_spot.R"))
source(file.path(root, "screen_coverage", "01_scripts", "R", "seq_transformer.R"))
source(file.path(root, "screen_coverage", "01_scripts", "R", "nohist_logistic.R"))
source(file.path(root, "screen_coverage", "01_scripts", "R", "predictions.R"))
torch_set_num_threads(1L)

# Folders, the run under test (--run) and its output file
cache_dir <- file.path(root, "screen_coverage", "02_cache")
ep_dir <- file.path(cache_dir, "episodes_v2")
out_dir <- file.path(root, "screen_coverage", "03_outputs", "past_only_test")
dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)
hit <- grep("^--run=", commandArgs(TRUE), value = TRUE)
RUN <- if (length(hit)) sub("^--run=", "", hit[1]) else "b2_s1-4"
tf_dir <- file.path(cache_dir, "experiments", "coverage_product", RUN)
out_csv <- file.path(out_dir, sprintf("past_only_test_episodes_%s.csv", RUN))





## ═════════════════════════════════════════════════════════════════════════════
## 01 - SETTINGS AND CACHED INPUTS ---------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

# As in 01_inputs/07_episode_predictions.R; check 1 below fails if these drift from the pipeline.
VLAG <- 6L
ROSTER_OFF <- min(DOMAIN_START, -50L)
TEST_OFFS <- c(-50L, -25L, -10L, 0L, 12L, 25L, 38L)
SCREENS_PER_GAME <- 3L

# Logistic inputs and the check tolerance
GEOM <- c("d_hs", "d_bd", "d_sd", "d_def", "bd_lvl", "sd_lvl", "h_lvl", "s_hoop", "bd_lvl_v", "sd_lvl_v", "tta_now")
LSF <- paste0("lsf_", 1:5)
CLOSE <- paste0(setdiff(GEOM, c("d_hs", "tta_now")), "_close")
FEATS <- c(GEOM, LSF, "closeness", CLOSE)
TOL <- 1e-6

RW <- readRDS(file.path(ep_dir, "rows.rds"))
o1 <- readRDS(file.path(tf_dir, sprintf("seqheads_%d.rds", RW$P$game_id[1])))
PAIRS <- isTRUE(o1$data$pairs)
MOTION <- if (is.null(o1$data$motion)) "step" else o1$data$motion
# The run's history cache (recorded since the spacing experiment, wide for histories past 1.6 s) and its spacing.
SQ_FILE <- if (!is.null(o1$data$cache)) o1$data$cache else if (MOTION == "trailing") "sequences_pairs_trailing.rds" else if (PAIRS) "sequences_pairs.rds" else "sequences.rds"
SQ <- readRDS(file.path(ep_dir, SQ_FILE))
HSTEP <- if (is.null(o1$data$spacing)) SQ$step else o1$data$spacing
VLAG_PAIR <- if (MOTION == "trailing") TRAIL_VLAG else SQ$step
# A run trained with --spot (2026-11-30) also reads the screen-set channels of R/screen_spot.R, rebuilt here too.
SPOT <- !is.null(o1$data$spot_version)
if (SPOT) stopifnot(PAIRS, identical(o1$data$spot_version, SPOT_VERSION), identical(SQ$spot_version, SPOT_VERSION))
# A run trained with --history=none (2026-11-28) reads one step and drops level hold and the contact memory.
DROP_FEATS <- if (is.null(o1$data$dropped_feats)) character(0) else o1$data$dropped_feats
DROP_CTX <- if (is.null(o1$data$dropped_ctx)) character(0) else o1$data$dropped_ctx
if (length(DROP_FEATS)) {
  SQ$base <- SQ$base[, , , !SQ$feats %in% DROP_FEATS, drop = FALSE]
  SQ$feats <- SQ$feats[!SQ$feats %in% DROP_FEATS]
}
SQ$ctx <- SQ$ctx[, !colnames(SQ$ctx) %in% DROP_CTX, drop = FALSE]
if (!is.null(o1$data$feats)) stopifnot(identical(SQ$feats, o1$data$feats), identical(colnames(SQ$ctx), o1$data$ctx_cols))

# Positions by fold
POSE <- readRDS(file.path(ep_dir, "positions.rds"))
# The run's in-game tendencies (the cached game-long shares, or earlier possessions only) and the one-moment logistic.
TEND <- if (is.null(o1$data$tendencies)) "game" else "prior_possessions"
TP <- readRDS(file.path(ep_dir, "tendencies_prior.rds"))
BL <- readRDS(file.path(ep_dir, "logistic_nohist.rds"))
stopifnot(identical(TP$keys, RW$X[, paste(id, off)]), identical(BL$keys, TP$keys), identical(BL$tendencies, TP$version),
          identical(BL$rules, PAST_ONLY_RULES), identical(BL$calls, RW$calls))
if (TEND == "prior_possessions") {
  stopifnot(identical(o1$data$tendencies$version, TP$version))
  SQ$ctx[, colnames(TP$lsf)] <- TP$lsf
}

# The caches belong to this run and to each other
stopifnot(identical(RW$rules, PAST_ONLY_RULES), identical(SQ$rules, PAST_ONLY_RULES), identical(SQ$screen_ids, RW$P$id),
          identical(POSE$screen_ids, RW$P$id), identical(o1$screen_ids, RW$P$id), identical(o1$data$name, "episodes_v2"),
          identical(o1$data$episode_rules, RW$episode_rules), !isTRUE(o1$data$dep_show), identical(o1$data$order, "time_first"))

# Screens, rows, offsets, five-coverage screens and the flat histories
P <- RW$P
X <- RW$X
CALLS <- RW$calls
BASE_OFFS <- SQ$base_offs
POS_OFFS <- (min(BASE_OFFS) - 2L * SQ$step):max(BASE_OFFS)
P5 <- readRDS(file.path(cache_dir, "per_frame_features.rds"))$P[order(game_id, f0)][call %in% CALLS]
NS <- nrow(P)
FLAT <- matrix(SQ$base, nrow = NS * length(BASE_OFFS))
K_STEPS <- o1$k_steps
cat("Run", RUN, if (PAIRS) "(with pair channels)" else "", "·", NS, "screens,", nrow(X), "rows ·", K_STEPS, "moments every", HSTEP, "frames from", SQ_FILE,
    "· tendencies", TEND, "\n")

# Sample: per game, screens with an earlier same-defense screen tagged within 2 s first (the old leak), then random.
set.seed(20261128)
draw <- function(v, n) v[sample.int(length(v), min(n, length(v)))]     # sample() misreads a single number

# Re-screens: an earlier screen by the same defense within 2 s
P[, rescreen := vapply(seq_len(.N), function(i) {
  any(P5$game_id == game_id[i] & P5$def_team == def_team[i] & P5$f0 < f0[i] & P5$f0 > f0[i] - 50)
}, NA)]

# Up to two re-screens per game, the rest random
pick <- P[, {
  r <- c(draw(which(rescreen), 2L), draw(which(!rescreen), SCREENS_PER_GAME))
  .(id = id[head(unique(r), SCREENS_PER_GAME)])
}, by = game_id]
cat("Sampled screens:", nrow(pick), "(re-screens among them:", P[id %in% pick$id, sum(rescreen)],
    "· new since the old cohort:", P[id %in% pick$id, sum(!old_cohort)], ")\n")





## ═════════════════════════════════════════════════════════════════════════════
## 02 - INPUT BUILDERS (THE PIPELINE'S OWN FUNCTIONS) --------------------------
## ═════════════════════════════════════════════════════════════════════════════

#' The four-player measures, clock and in-game tendencies for screen p at frame `at`
#'   (as 01_inputs/07_episode_predictions.R), the tendencies counted under `scope` (R/past_only.R).
logistic_inputs <- function(B, scr, p, at, scope = TEND) {
  fp <- four_player_features(B, p, at, VLAG)
  sf <- so_far_shares(scr, data.table(game_id = p$game_id, def_team = p$def_team, f0 = p$f0, frame = at, poss = p$poss),
                      CALLS, scope = scope)

  # Inputs in the logistic's order, with the closeness products
  v <- c(unlist(fp[, GEOM[GEOM != "tta_now"], with = FALSE]), tta_now = min(fp$sc_now, fp$gc_now, 24, na.rm = TRUE),
         setNames(log(sf[1, ]), LSF))
  cl <- 1 / (1 + v[["d_hs"]] / 5)
  c(v, closeness = cl, setNames(v[sub("_close$", "", CLOSE)] * cl, CLOSE))
}

#' The stored history of one screen [1, frames, 10, features], with the pair channels when the run reads them.
screen_base <- function(PX, PY) {
  base <- sequence_base(PX, PY, POS_OFFS, BASE_OFFS, SQ$step, motion = MOTION)
  if (PAIRS) {
    pc <- pair_channels(base, VLAG_PAIR)
    nb <- dim(base)
    base <- array(c(base, pc), c(nb[1:3], nb[4] + length(PAIR_FEATS)), dimnames = list(NULL, NULL, NULL, c(dimnames(base)[[4]], PAIR_FEATS)))
  }
  if (SPOT) base <- spot_channels(base, BASE_OFFS, VLAG_PAIR)$base
  base[, , , !dimnames(base)[[4]] %in% DROP_FEATS, drop = FALSE]
}

#' The transformer's inputs for screen p at offset `off`: history [1, 10, k, features] and context.
seq_inputs <- function(B, scr, p, off) {
  # Roster and positions, then the stored history and the moments the run reads
  ro <- c(p$H, p$S, p$BD, p$SD, other_six(B, p, p$f0 + ROSTER_OFF))
  pos <- ten_player_positions(B, p, matrix(ro, 1L), POS_OFFS)
  base <- screen_base(pos$PX, pos$PY)
  hist <- seq_history(matrix(base, nrow = dim(base)[2]), 1L, 1L, off, K_STEPS, BASE_OFFS, HSTEP, SQ$feats, SQ$flip)

  # Contact memory, logistic inputs and the context
  mem <- contact_memory(pos$PX, pos$PY, 1L, off, POS_OFFS)
  li <- logistic_inputs(B, scr, p, p$f0 + off)
  d_hs <- li[["d_hs"]]
  ctx <- c(li[c("tta_now", LSF)], closeness = 1 / (1 + d_hs / 5), hs_min = if (is.na(mem[1, 1])) d_hs else mem[1, 1],
           since_hs_min = if (is.na(mem[1, 2])) 0 else mem[1, 2])
  ctx <- ctx[!names(ctx) %in% DROP_CTX]
  # The one-moment logistic: the prediction frame as stored (not mirrored), and tendencies from earlier possessions.
  h1 <- seq_history(matrix(base, nrow = dim(base)[2]), 1L, 1L, off, 1L, BASE_OFFS, HSTEP, SQ$feats, character(0))
  lp <- if (TEND == "prior_possessions") li else logistic_inputs(B, scr, p, p$f0 + off, "prior_possessions")
  lctx <- c(lp[c("tta_now", LSF)], closeness = 1 / (1 + d_hs / 5))
  list(hist = hist, ctx = ctx, roster = ro, h1 = h1, lctx = lctx)
}

#' A copy of the bundle and the screens with everything strictly after frame `at` scrambled (or, with `at_frame_only`,
#'   the prediction frame itself, as a negative control).
#' As in zz_Archive/05_test_past_only.R.
scramble <- function(B, scr, at, seed, at_frame_only = FALSE) {
  # Move every later position by up to 12 ft and drop 30% of them
  set.seed(seed)
  B2 <- B
  B2$P <- copy(B$P)
  hit <- if (at_frame_only) which(B2$P$frame == at) else which(B2$P$frame > at)
  n <- length(hit)
  set(B2$P, hit, "x", B2$P$x[hit] + runif(n, -12, 12))
  set(B2$P, hit, "y", B2$P$y[hit] + runif(n, -12, 12))
  if (!at_frame_only) B2$P <- B2$P[-draw(hit, round(0.3 * n))]
  setkey(B2$P, frame, pid)

  # Random clocks after the frame
  B2$Fr <- copy(B$Fr)
  fh <- which(B2$Fr$frame > at)
  set(B2$Fr, fh, "sc", runif(length(fh), 0, 24))
  set(B2$Fr, fh, "gc", runif(length(fh), 0, 600))
  setkey(B2$Fr, frame)

  # Random coverages for screens not readable yet
  scr2 <- copy(scr)
  later <- which(scr2$f0 + KNOWN_AFTER > at)
  if (!at_frame_only) set(scr2, later, "call", sample(CALLS, length(later), replace = TRUE))
  list(B = B2, scr = scr2)
}

# The rules before 2026-11-12, for the negative controls (as zz_Archive/05_test_past_only.R).
pos_old <- function(B, frames, ids) {
  # Old lookup: nearest frame either side, up to 2 away
  out <- data.table(x = rep(NA_real_, length(frames)), y = NA_real_, poss = NA_character_)
  for (d in c(0L, -1L, 1L, -2L, 2L)) {
    miss <- which(is.na(out$x))
    if (!length(miss)) break
    q_frame <- frames[miss] + d
    q_id <- ids[miss]
    hit <- B$P[.(q_frame, q_id), .(x, y, poss), nomatch = NA]
    out[miss, `:=`(x = hit$x, y = hit$y, poss = hit$poss)]
  }
  out
}
so_far_old_rule <- function(screens, rows, calls) so_far_shares(screens, rows, calls, known_after = -1e9)

#' The screens with the coverage of every earlier screen in p's own possession that is readable by frame `at`
#'   replaced by another coverage.
#' Returns list(scr, n) with n the number of screens changed.
scramble_same_possession <- function(scr, p, at, seed) {
  set.seed(seed)
  scr2 <- copy(scr)
  hit <- which(scr2$game_id == p$game_id & scr2$def_team == p$def_team & scr2$poss == p$poss & scr2$f0 < p$f0 &
                 scr2$f0 + KNOWN_AFTER <= at)
  if (length(hit)) set(scr2, hit, "call", vapply(scr2$call[hit], function(cc) sample(setdiff(CALLS, cc), 1L), ""))
  list(scr = scr2, n = length(hit))
}





## ═════════════════════════════════════════════════════════════════════════════
## 03 - PREDICTION HELPERS -----------------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

# The one-moment logistic's saved fit for one held-out game (02_models/01_logistic_nohist.R):
#   the design rebuilt from the prediction frame, read as turned and mirrored, and blended like the live model.
# Returns the design as turned (for the scrambled-future check) and the blended probabilities.
games <- sort(unique(pick$game_id))

# Position-group column names
SW_NAMES <- as.vector(t(outer(c("h", "s", "bd", "sd"), POSE$cols, paste, sep = "_")))
log_predictor <- function(g) {
  # This fold's coefficients and hard positions
  f <- BL$fits[[as.character(g)]]
  pa <- POSE$pos_hard[[as.character(g)]]
  beta <- do.call(cbind, lapply(f$coef[CALLS], function(m) m[c("(Intercept)", f$inputs), 1]))

  # Softmax over the five coverages
  soft <- function(Z) {
    e <- cbind(1, Z) %*% beta
    e <- exp(e - max(e))
    e / sum(e)
  }
  function(inp, k) {
    # Design and scaling, as turned and mirrored
    sw <- matrix(unlist(lapply(1:4, function(s) pa[k, s, ])), 1, dimnames = list(NULL, SW_NAMES))
    ds <- logistic_design(inp$h1, SQ$feats, matrix(inp$lctx[LOGIT_CTX], 1, dimnames = list(NULL, LOGIT_CTX)), sw, SQ$flip)
    stopifnot(identical(ds$flip_cols, f$flip_cols), identical(names(f$scaler$mu), colnames(ds$turned)))
    Dm <- ds$turned
    Dm[, ds$flip_cols] <- -Dm[, ds$flip_cols]
    Zt <- logistic_scale(ds$turned, f$scaler, ds$absent, ds$pair_ok)
    Zm <- logistic_scale(Dm, f$scaler, ds$absent, ds$pair_ok)
    stopifnot(identical(colnames(Zt), f$inputs))

    # Blend by the screener's y
    wt <- orientation_weight(inp$h1[1, 2, 1, match("y", SQ$feats)])
    list(design = ds$turned, prob = as.vector(soft(Zt) * wt + soft(Zm) * (1 - wt)))
  }
}

# The run's saved networks for one held-out game, averaged over random starts.
# The switch part reads the four screen players' position groups (episodes_v2/positions.rds, this game's fold),
#   fixed per screen and built without this game, so they cannot look ahead.
seq_predictor <- function(g) {
  # This fold's networks, scaling and positions
  o <- readRDS(file.path(tf_dir, sprintf("seqheads_%d.rds", g)))
  nets <- lapply(file.path(tf_dir, basename(o$nets)), torch_load)
  for (n in nets) n$eval()
  nm <- o$norm
  pa <- POSE$pos[[as.character(g)]]
  function(inp, k) {

    # Average the networks' forecast for one row
    xt <- standardise_history(inp$hist, nm)
    ct <- torch_tensor(matrix((inp$ctx[colnames(SQ$ctx)] - nm$cmu) / nm$csd, 1))
    st <- torch_tensor(matrix(as.vector(t(pa[k, , ])), 1))
    Reduce(`+`, lapply(nets, function(n) as_array(with_no_grad(joint_logp(n(xt, ct, st))$exp())))) / length(nets)
  }
}





## ═════════════════════════════════════════════════════════════════════════════
## 04 - RUN THE CHECKS ---------------------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

# Results table and a tolerance check
res <- list()
add <- function(...) res[[length(res) + 1L]] <<- data.table(...)
same <- function(a, b) isTRUE(all.equal(unname(unlist(a)), unname(unlist(b)), tolerance = TOL))
pf <- match(PAIR_FEATS, SQ$feats)
for (g in games) {
  # Each game's bundle, predictors and saved fold file
  B <- readRDS(file.path(root, "web", "cache", "explore", sprintf("bundle_%d.rds", g)))
  predict_seq <- seq_predictor(g)
  predict_log <- log_predictor(g)
  sc <- readRDS(file.path(tf_dir, sprintf("seqheads_%d.rds", g)))
  for (sid in pick[game_id == g]$id) {
    # Each sampled screen at each test offset
    k <- match(sid, P$id)
    p <- P[k]
    for (o in TEST_OFFS) {
      r <- which(X$idx == k & X$off == o)
      if (!length(r)) next

      # Inputs from the real data and from a scrambled future
      at <- p$f0 + o
      seed <- k * 1000L + o + 100L
      li <- logistic_inputs(B, P5, p, at)
      si <- seq_inputs(B, P5, p, o)
      S2 <- scramble(B, P5, at, seed)
      li2 <- logistic_inputs(S2$B, S2$scr, p, at)
      si2 <- seq_inputs(S2$B, S2$scr, p, o)
      # Check 1: the rebuilt inputs are the cached ones (for the logistic, its saved forecast is reproduced below).
      pl1 <- predict_log(si, k)
      pl2 <- predict_log(si2, k)
      c1_log <- isTRUE(all.equal(pl1$prob, unname(BL$prob[r, ]), tolerance = 1e-6))
      c1_seq <- same(si$hist, seq_history(FLAT, NS, k, o, K_STEPS, BASE_OFFS, HSTEP, SQ$feats, SQ$flip)) &&
        same(si$ctx, SQ$ctx[r, names(si$ctx)]) && identical(as.integer(si$roster), as.integer(SQ$roster[k, ]))
      # Check 2: scrambling the future leaves the inputs identical.
      c2_log <- identical(li, li2) && identical(pl1$design, pl2$design)
      c2_seq <- identical(si$hist, si2$hist) && identical(si$ctx, si2$ctx)
      # Check 3: predictions identical, and equal to the cached held-out ones.
      ps1 <- predict_seq(si, k)
      ps2 <- predict_seq(si2, k)
      c3_log <- identical(pl1$prob, pl2$prob) && c1_log
      c3_seq <- identical(ps1, ps2) && isTRUE(all.equal(as.vector(ps1), sc$prob[match(r, sc$rows), ], tolerance = 1e-4))
      # Negative controls: scrambling the prediction frame itself must change the inputs,
      #   and the pair channels of the two screen defenders wherever a pair is present now.
      S3 <- scramble(B, P5, at, seed, at_frame_only = TRUE)
      nc_now <- !identical(li, logistic_inputs(S3$B, S3$scr, p, at))
      nc_pair <- NA
      if (PAIRS) {
        now <- si$hist[1, 3:4, 1L, , drop = FALSE]                     # step 1 is the prediction frame
        if (any(now[, , , match(c("to_h_ok", "to_s_ok"), SQ$feats)] == 1)) {
          si3 <- seq_inputs(S3$B, S3$scr, p, o)
          nc_pair <- !identical(now[, , , pf], si3$hist[1, 3:4, 1L, pf, drop = FALSE])
        }
      }
      rows1 <- data.table(game_id = p$game_id, def_team = p$def_team, f0 = p$f0, frame = at, poss = p$poss)
      nc_old_so_far <- !identical(so_far_old_rule(P5, rows1, CALLS), so_far_old_rule(S2$scr, rows1, CALLS))
      # Same possession: other coverages for every readable earlier screen of this possession change nothing the
      #   logistic reads (nor the run, with --tendencies=prior), and change the game-long shares.
      SP <- scramble_same_possession(P5, p, at, seed + 7L)
      sp_same <- identical(predict_log(seq_inputs(B, SP$scr, p, o), k)$prob, pl1$prob)
      if (TEND == "prior_possessions") sp_same <- sp_same && identical(seq_inputs(B, SP$scr, p, o)$ctx, si$ctx)
      sp_game_changes <- if (SP$n) !identical(so_far_shares(P5, rows1, CALLS), so_far_shares(SP$scr, rows1, CALLS)) else NA

      # The old rule's position lookup uses later frames when the handler is missing at the frame.
      # The new rule does not.
      Bgap <- B
      Bgap$P <- B$P[!(pid == p$H & frame %in% c(at, at - 1L))]
      Sgap <- scramble(Bgap, P5, at, seed)
      nc_old_pos <- !identical(pos_old(Bgap, at, p$H), pos_old(Sgap$B, at, p$H))
      nc_new_pos <- !identical(pos_past(Bgap, at, p$H), pos_past(Sgap$B, at, p$H))

      # One row of results
      add(game_id = g, id = sid, off = o, rescreen = p$rescreen, eligible = X$eligible[r], matches_cache_logistic = c1_log,
          matches_cache_transformer = c1_seq, future_scrambled_inputs_same_logistic = c2_log,
          future_scrambled_inputs_same_transformer = c2_seq, future_scrambled_prediction_same_logistic = c3_log,
          future_scrambled_prediction_same_transformer = c3_seq, control_scrambling_now_changes_inputs = nc_now,
          control_scrambling_now_changes_pairs = nc_pair, control_old_so_far_rule_sees_future = nc_old_so_far,
          control_old_lookup_sees_future = nc_old_pos, new_lookup_sees_future = nc_new_pos,
          same_possession_screens_scrambled = SP$n, same_possession_scrambled_tendencies_same = sp_same,
          control_game_long_rule_sees_same_possession = sp_game_changes)
    }
  }
  cat("Game", g, "done\n")
}

# Save every row
R <- rbindlist(res)
if (!PAIRS) R[, control_scrambling_now_changes_pairs := NULL]
fwrite(R, out_csv)





## ═════════════════════════════════════════════════════════════════════════════
## 05 - VERDICT ----------------------------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

# Checks every row must pass
must_all <- c("matches_cache_logistic", "matches_cache_transformer", "future_scrambled_inputs_same_logistic",
              "future_scrambled_inputs_same_transformer", "future_scrambled_prediction_same_logistic",
              "future_scrambled_prediction_same_transformer", "control_scrambling_now_changes_inputs",
              "same_possession_scrambled_tendencies_same")

# Passing rows per check
summ <- R[, lapply(.SD, sum), .SDcols = c(must_all, "control_old_so_far_rule_sees_future", "control_old_lookup_sees_future",
                                         "new_lookup_sees_future")]
cat("\nRows checked:", nrow(R), "(", R[, sum(off > 25L)], "after +1 s )\nPassing rows per check:\n")
print(melt(summ, measure.vars = names(summ), variable.name = "check", value.name = "rows_true"))
if (PAIRS) {
  cat("Pair control: scrambling the prediction frame changed the pair channels on",
      R[, sum(control_scrambling_now_changes_pairs, na.rm = TRUE)], "of", R[, sum(!is.na(control_scrambling_now_changes_pairs))],
      "rows with a pair present\n")
}

# Failed checks, and controls that never triggered
fail <- c(must_all[!vapply(must_all, function(m) all(R[[m]]), NA)],
          if (PAIRS && !isTRUE(all(R$control_scrambling_now_changes_pairs, na.rm = TRUE))) "control_scrambling_now_changes_pairs",
          if (PAIRS && !any(!is.na(R$control_scrambling_now_changes_pairs))) "control_scrambling_now_changes_pairs (never checked)",
          if (any(R$new_lookup_sees_future)) "new_lookup_sees_future",
          if (!any(R$control_old_lookup_sees_future)) "control_old_lookup_sees_future (never triggered)",
          if (!any(R$control_old_so_far_rule_sees_future)) "control_old_so_far_rule_sees_future (never triggered)",
          if (!any(R$control_game_long_rule_sees_same_possession, na.rm = TRUE)) "control_game_long_rule_sees_same_possession (never triggered)")
cat("Same possession: rows with an earlier readable screen in the possession", R[, sum(same_possession_screens_scrambled > 0)],
    "· game-long shares changed on", R[, sum(control_game_long_rule_sees_same_possession, na.rm = TRUE)], "of them\n")

# Stop on a failure
if (length(fail)) stop("PAST-ONLY TEST FAILED: ", paste(fail, collapse = "; "))
cat("\nPAST-ONLY TEST PASSED (", RUN, "): scrambling everything after the prediction frame changed no input and no prediction.\n")
