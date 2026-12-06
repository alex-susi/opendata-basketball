# Loaders for the screen-coverage predictions, all in the row order of logistic_per_frame.rds: the logistic baseline
#   (01_inputs/01_logistic_baseline.R) and the live time-aware transformer (02_models/02_train_transformer.R).
# Used by 03_evaluation/07_evaluate.R, zz_Archive/05_test_past_only.R and 04_site/01_export_live.R.
#
# Every fold file must have been built under the same rules
#   (PAST_ONLY_RULES) and for the same screens as logistic_per_frame.rds;
#   a stale file stops the load instead of being placed on the wrong rows.
# (The loaders for the archived token transformers are in zz_Archive/R/predictions.R.)

suppressPackageStartupMessages(library(data.table))

SEQ_MODEL <- "time-aware transformer, two heads, position groups in the switch part, pair distances, trailing speeds, no turn input, screen-set inputs from the screen spot, 0.8 s history (5 moments 0.2 s apart), in-game tendencies from earlier possessions only, trained on the episode rows (main-curve stopping, 4 starts), both court orientations blended within 1 ft of the middle"
# The live release (02_models/05_promote_prior.R, 2026-12-05: in-game tendencies from earlier possessions only),
#   named in the site files.
LIVE_RELEASE <- "live_2026-12-05_prior"
# Orientation blend (owner, 2026-11-29, 03_evaluation/06_orientation_blend.R):
#   the live networks read each history as turned for the attack and mirrored,
#   and the two forecasts are blended with weight orientation_weight(y) on the as-turned one,
#   y being the screener's own y at the prediction frame (an input the networks already read).
# Beyond BLEND_TAU ft from the middle the weight is 0 or 1, which is the mirror rule of seq_history,
#   so the prediction only changes near the middle.
BLEND_TAU <- 1
orientation_weight <- function(scr_y, tau = BLEND_TAU) pmin(1, pmax(0, .5 + scr_y / (2 * tau)))
# The live model until 2026-11-15 (stopped on the flat score, 2 random starts),
#   kept for the comparisons that reported against it (zz_Archive/16_screen_timing_check.R,
#   zz_Archive/18_timing_compare.R, zz_Archive/20_hoop_speed_compare.R).
SEQ_FLAT_DIR <- c("screen_coverage", "02_cache", "v2_flat_2026-11-12", "tf")
# The live model from 2026-11-15 to 2026-11-19 (one shared final layer, no position groups),
#   kept for the personnel experiment's comparisons (zz_Archive/31_personnel_compare.R,
#   zz_Archive/32_switch_head_compare.R), which report against it as "live".
SEQ_MAIN_DIR <- c("screen_coverage", "02_cache", "v2_main_2026-11-15", "tf")
# The live model from 2026-11-19 to 2026-11-28 (position groups in the switch part, trained on the old rows,
#   no pair channels), kept for comparisons against it.
# Also frozen as release live_2026-11-19_switch_positions.
SEQ_SWITCH_DIR <- c("screen_coverage", "02_cache", "v2_switch_2026-11-19", "tf")
# The live model on 2026-11-28 before trailing B2 (B2, pair distances, speeds over 0.2 s),
#   kept for comparisons against it.
# Also frozen as release live_2026-11-28_pairs.
SEQ_PAIRS_DIR <- c("screen_coverage", "02_cache", "v2_pairs_2026-11-28", "tf")
# The live model from 2026-11-28 (night) to 2026-11-29 (trailing B2, with turn), kept for comparisons against it.
# Also frozen as release live_2026-11-28_trailing.
SEQ_TRAIL_DIR <- c("screen_coverage", "02_cache", "v2_trailing_2026-11-28", "tf")
# The live model on 2026-11-29 before the orientation blend (trailing B2 without turn, one orientation per frame),
#   kept for comparisons against it.
# Also frozen as release live_2026-11-29_noturn.
SEQ_NOTURN_DIR <- c("screen_coverage", "02_cache", "v2_noturn_2026-11-29", "tf")
# The live model from 2026-11-29 (late night) to 2026-11-30 (no-turn networks with the orientation blend),
#   kept for comparisons against it.
# Also frozen as release live_2026-11-29_blend.
SEQ_BLEND_DIR <- c("screen_coverage", "02_cache", "v2_blend_2026-11-29", "tf")
# The live model from 2026-11-30 to 2026-12-01 (screen-set inputs, 1.6 s history of 9 moments 0.2 s apart, blended),
#   kept for comparisons against it.
# Also frozen as release live_2026-11-30_spot.
SEQ_SPOT_DIR <- c("screen_coverage", "02_cache", "v2_spot_2026-11-30", "tf")

#' The baseline step's screens, frame rows, logistic predictions and baselines (01_inputs/01_logistic_baseline.R).
load_logistic <- function(root) readRDS(file.path(root, "screen_coverage", "02_cache", "logistic_per_frame.rds"))

#' Read one transformer fold file, stopping if it was built under other rules or for other screens than `L`.
read_fold <- function(path, L) {
  if (!file.exists(path)) stop("Missing ", path)
  o <- readRDS(path)
  if (is.null(L$rules) || !identical(o$rules, L$rules) || !identical(o$screen_ids, L$P$id)) {
    stop(basename(path), " was built under other rules or for other screens than logistic_per_frame.rds: retrain it")
  }
  o
}

#' The live transformer (02_models/02_train_transformer.R), in X's row order: joint-call probabilities [rows x 5],
#'   head probabilities [rows x 3] (switch, under | not switch,
#'   show | not switch) and attention [rows x 10] over the fixed roster of 01_inputs/02_build_sequences.R (handler,
#'   screener, their defenders, three attackers, three defenders).
#' `tf_dir` defaults to the live folds (02_cache/tf); pass do.call(file.path, c(list(root),
#'   SEQ_FLAT_DIR)) for the model that was live until 2026-11-15.
load_seqheads <- function(root, tf_dir = file.path(root, "screen_coverage", "02_cache", "tf")) {
  L <- load_logistic(root)
  X <- L$X
  # Gather the ten fold files into X's row order.
  out <- list(prob = matrix(NA_real_, nrow(X), 5), heads = matrix(NA_real_, nrow(X), 3), att = matrix(NA_real_, nrow(X), 10))
  for (g in sort(unique(X$game_id))) {
    o <- read_fold(file.path(tf_dir, sprintf("seqheads_%d.rds", g)), L)
    out$prob[o$rows, ] <- o$prob
    out$heads[o$rows, ] <- o$heads
    out$att[o$rows, ] <- o$att
  }
  out
}

# The live model from 2026-12-01 to 2026-12-05 (0.8 s history,
#   in-game tendencies counting every earlier screen of the game once readable), kept for comparisons against it.
# Also frozen as release live_2026-12-01_short.
SEQ_SHORT_DIR <- c("screen_coverage", "02_cache", "v2_short_2026-12-01", "tf")
# The one-moment transformer (02_models/02_train_transformer.R --history=none,
#   tendencies from earlier possessions only), blended over both orientations by 02_models/04_blend_run.R.
# A comparison model for the page only.
SEQ_NOHIST_DIR <- c("screen_coverage", "02_cache", "nohist_2026-12-05", "tf")

# The logistic baseline since 2026-12-05 (02_models/01_logistic_nohist.R):
#   the live model's inputs at the prediction frame only, ridge multinomial,
#   blended over both orientations like the live model.
BASELINE_MODEL <- "one-moment logistic baseline: the live inputs at the prediction frame, ridge multinomial, both orientations blended"

#' The one-moment logistic baseline's joint-call probabilities [rows x 5] in the row order of logistic_per_frame.rds,
#'   matched by screen and frame from the episode rows it was fitted on.
load_baseline <- function(root, L = load_logistic(root)) {
  B <- readRDS(file.path(root, "screen_coverage", "02_cache", "episodes_v2", "logistic_nohist.rds"))
  if (!identical(B$rules, L$rules) || !identical(B$calls, L$calls)) stop("logistic_nohist.rds was built under other rules: refit it")
  m <- match(L$X[, paste(id, off)], B$keys)
  if (anyNA(m)) stop("logistic_nohist.rds is missing graded rows: refit it")
  B$prob[m, , drop = FALSE]
}

#' The in-game tendencies since 2026-12-05 (01_inputs/11_prior_tendencies.R:
#'   earlier possessions only) as shares [rows x 5] in the row order of logistic_per_frame.rds, with attr "n_counted"
#'   (screens counted).
#' These replace X$so_far_1..5 and X$n_so_far, which count every earlier screen of the game.
load_tendencies <- function(root, L = load_logistic(root)) {
  TP <- readRDS(file.path(root, "screen_coverage", "02_cache", "episodes_v2", "tendencies_prior.rds"))
  if (!identical(TP$rules, L$rules)) stop("tendencies_prior.rds was built under other rules: rebuild it")
  m <- match(L$X[, paste(id, off)], TP$keys)
  if (anyNA(m)) stop("tendencies_prior.rds is missing graded rows: rebuild it")
  out <- TP$so_far[m, , drop = FALSE]
  attr(out, "n_counted") <- TP$n_counted[m]
  out
}
