# Loaders for the screen-coverage predictions, all in the row order of logistic_per_frame.rds: the logistic baseline
# (01_logistic_baseline.R) and the live time-aware transformer (03_train_transformer.R). Used by 04_evaluate.R,
# 05_test_past_only.R and 06_export_live.R.
#
# Every fold file must have been built under the same rules (PAST_ONLY_RULES) and for the same screens as
# logistic_per_frame.rds; a stale file stops the load instead of being placed on the wrong rows. (The loaders for the
# archived token transformers are in zz_Archive/R/predictions.R.)

suppressPackageStartupMessages(library(data.table))

SEQ_MODEL <- "time-aware transformer, two heads, position groups in the switch part, pair distances, trailing speeds, no turn input, trained on the episode rows (main-curve stopping, 4 starts)"
# The live release (52_promote_noturn.R), named in the site files.
LIVE_RELEASE <- "live_2026-11-29_noturn"
# The live model until 2026-11-15 (stopped on the flat score, 2 random starts), kept for the comparisons that
# reported against it (16_screen_timing_check.R, 18_timing_compare.R, 20_hoop_speed_compare.R).
SEQ_FLAT_DIR <- c("screen_coverage", "02_cache", "v2_flat_2026-11-12", "tf")
# The live model from 2026-11-15 to 2026-11-19 (one shared final layer, no position groups), kept for the personnel
# experiment's comparisons (31_personnel_compare.R, 32_switch_head_compare.R), which report against it as "live".
SEQ_MAIN_DIR <- c("screen_coverage", "02_cache", "v2_main_2026-11-15", "tf")
# The live model from 2026-11-19 to 2026-11-28 (position groups in the switch part, trained on the old rows, no pair
# channels), kept for comparisons against it. Also frozen as release live_2026-11-19_switch_positions.
SEQ_SWITCH_DIR <- c("screen_coverage", "02_cache", "v2_switch_2026-11-19", "tf")
# The live model on 2026-11-28 before trailing B2 (B2, pair distances, speeds over 0.2 s), kept for comparisons
# against it. Also frozen as release live_2026-11-28_pairs.
SEQ_PAIRS_DIR <- c("screen_coverage", "02_cache", "v2_pairs_2026-11-28", "tf")
# The live model from 2026-11-28 (night) to 2026-11-29 (trailing B2, with turn), kept for comparisons against it.
# Also frozen as release live_2026-11-28_trailing.
SEQ_TRAIL_DIR <- c("screen_coverage", "02_cache", "v2_trailing_2026-11-28", "tf")

#' The baseline step's screens, frame rows, logistic predictions and baselines (01_logistic_baseline.R).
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

#' The live transformer (03_train_transformer.R), in X's row order: joint-call probabilities [rows x 5], head
#' probabilities [rows x 3] (switch, under | not switch, show | not switch) and attention [rows x 10] over the fixed
#' roster of 02_build_sequences.R (handler, screener, their defenders, three attackers, three defenders).
#' `tf_dir` defaults to the live folds (02_cache/tf); pass do.call(file.path, c(list(root), SEQ_FLAT_DIR)) for the
#' model that was live until 2026-11-15.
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
