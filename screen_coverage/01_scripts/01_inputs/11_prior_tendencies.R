## ═════════════════════════════════════════════════════════════════════════════
# Screen coverage, 01_inputs/11: in-game tendencies from earlier possessions only (owner, 2026-12-05).
#   Rscript screen_coverage/01_scripts/01_inputs/11_prior_tendencies.R
#
# Until now a defense's in-game tendencies counted every earlier screen in the game once its coverage was readable
#   (1 s after its pick frame), so a screen 5 s earlier in the same possession counted.
# The owner asked that only screens from earlier possessions count.
# This step rebuilds the five shares on every episode row with so_far_shares(scope = "prior_possessions")
#   (R/past_only.R) and checks that the old rule still reproduces the cached shares first.
#
# The new shares replace the five log shares in the transformer's context
#   (02_models/02_train_transformer.R --tendencies=prior) and feed the one-moment logistic
#   (02_models/01_logistic_nohist.R).
#
# Writes screen_coverage/02_cache/episodes_v2/tendencies_prior.rds (so_far [rows x 5], lsf [rows x 5], n_counted,
#   in the row order of rows.rds) and screen_coverage/03_outputs/tendencies/: change_summary.csv, changed_screens.csv.
## ═════════════════════════════════════════════════════════════════════════════

# Repository root, three folders above this script
source_root <- function() {
  args <- commandArgs(FALSE)
  script <- sub("^--file=", "", grep("^--file=", args, value = TRUE))
  normalizePath(file.path(dirname(normalizePath(script)), "..", "..", ".."), winslash = "/")
}
root <- source_root()

# Packages, helpers and folders
suppressPackageStartupMessages(library(data.table))
source(file.path(root, "screen_coverage", "01_scripts", "R", "past_only.R"))
source(file.path(root, "screen_coverage", "01_scripts", "R", "window_weights.R"))
cache_dir <- file.path(root, "screen_coverage", "02_cache")
ep_dir <- file.path(cache_dir, "episodes_v2")
out_dir <- file.path(root, "screen_coverage", "03_outputs", "tendencies")
dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)





## ═════════════════════════════════════════════════════════════════════════════
## 01 - SCREENS AND ROWS -------------------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

# Every five-coverage screen, tracked or not (as 01_inputs/07_episode_predictions.R),
#   and the episode rows with their own screen's possession.
cached <- readRDS(file.path(cache_dir, "per_frame_features.rds"))
RW <- readRDS(file.path(ep_dir, "rows.rds"))
SQ <- readRDS(file.path(ep_dir, "sequences_pairs_trailing_spot.rds"))
stopifnot(identical(cached$rules, PAST_ONLY_RULES), identical(RW$rules, PAST_ONLY_RULES), identical(SQ$screen_ids, RW$P$id))

# The five coverages, and each episode row's possession
CALLS <- RW$calls
P5 <- cached$P[order(game_id, f0)][call %in% CALLS]
X <- RW$X
X[RW$P, on = "id", poss := i.poss]
stopifnot(!anyNA(P5$poss), !anyNA(X$poss))





## ═════════════════════════════════════════════════════════════════════════════
## 02 - OLD RULE REPRODUCES, NEW RULE ------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

# Old rule: the same defense's earlier screens in the game, checked against the cached shares
SO <- so_far_shares(P5, X, CALLS)
old_sf <- as.matrix(X[, paste0("so_far_", seq_along(CALLS)), with = FALSE])
old_ctx <- SQ$ctx[, paste0("lsf_", seq_along(CALLS))]
stopifnot(max(abs(SO - old_sf)) < 1e-12, max(abs(log(SO) - old_ctx)) < 1e-12)
cat("Old rule reproduces the cached shares and the context's log shares\n")

# New rule: only screens from earlier possessions count, with log shares for the context
SN <- so_far_shares(P5, X, CALLS, scope = "prior_possessions")
n_old <- attr(SO, "n_counted")
n_new <- attr(SN, "n_counted")
stopifnot(all(n_new <= n_old))
colnames(SN) <- paste0("so_far_", seq_along(CALLS))
lsf <- log(SN)
colnames(lsf) <- paste0("lsf_", seq_along(CALLS))





## ═════════════════════════════════════════════════════════════════════════════
## 03 - HOW MUCH CHANGES --------------------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

# Rows and screens whose count drops, and how far the shares move.
# "Alone" scores: the tendencies by themselves as a forecast, on the eligible rows,
#   each screen's frames averaged on the main curve then screens averaged.
X[, `:=`(n_old = n_old, n_new = n_new, dropped = n_old - n_new, moved = rowSums(abs(SN - SO)) / 2)]

# Log loss of the old and new tendencies alone, with the main-curve weights
y <- match(X$call, CALLS)
X[, `:=`(ll_old = -log(SO[cbind(.I, y)]), ll_new = -log(SN[cbind(.I, y)]), w = window_weight(off, "main"))]
# Eligible rows, averaged per screen
el <- X[eligible == TRUE]
by_screen <- el[w > 0, .(ll_old = sum(w * ll_old) / sum(w), ll_new = sum(w * ll_new) / sum(w), dropped = max(dropped),
                        moved = max(moved)), by = .(id, game_id, def_team, poss)]

# One-row summary of the change
summ <- data.table(
  rows = nrow(X), eligible_rows = nrow(el), screens = uniqueN(X$id),
  rows_with_a_dropped_screen = sum(X$dropped > 0), eligible_rows_with_a_dropped_screen = sum(el$dropped > 0),
  screens_with_a_dropped_screen = uniqueN(X[dropped > 0]$id),
  mean_counted_old_eligible = mean(el$n_old), mean_counted_new_eligible = mean(el$n_new),
  most_dropped_on_a_row = max(X$dropped), mean_share_moved_where_changed = mean(X[dropped > 0]$moved),
  max_share_moved = max(X$moved),
  alone_main_curve_old = mean(by_screen$ll_old), alone_main_curve_new = mean(by_screen$ll_new))

# Print and save
print(t(summ))
fwrite(summ, file.path(out_dir, "change_summary.csv"))
fwrite(by_screen[dropped > 0][order(-moved)], file.path(out_dir, "changed_screens.csv"))





## ═════════════════════════════════════════════════════════════════════════════
## 04 - SAVE --------------------------------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

saveRDS(list(so_far = SN, lsf = lsf, n_counted = n_new, keys = X[, paste(id, off)], screen_ids = RW$P$id,
             rules = PAST_ONLY_RULES, episode_rules = RW$episode_rules, version = SO_FAR_PRIOR_VERSION,
             made = format(Sys.time(), "%Y-%m-%d %H:%M:%S")),
        file.path(ep_dir, "tendencies_prior.rds"))
cat("Wrote", file.path(ep_dir, "tendencies_prior.rds"), "\n")
