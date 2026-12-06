## ═════════════════════════════════════════════════════════════════════════════
# Screen coverage, 01_inputs/10: screen-set inputs measured from where the screen was set (owner, 2026-11-30).
#   Rscript screen_coverage/01_scripts/01_inputs/10_screen_spot_cache.R [--wide]
#
# The owner treats SkillCorner's pick frame as the ground truth for when the screen happened.
# From that frame on, the screen spot is the screener's position at it,
#   and the screener-relative inputs gain versions measured from the spot,
#   so a rolling screener no longer drags every defender's level with him (Tavares at +1.00 s on pick-184439-4-161).
# The 15 channels and the frozen level hold are built by spot_channels() in R/screen_spot.R
#   (also used by 02_models/03_test_past_only_episodes.R) and added to the trailing cache,
#   nothing removed. y-type channels (rel_sy, to_p_y, to_p_vy) are mirrored with the rest,
#   and to_p_* channels are masked by to_p_ok.
#
# Writes screen_coverage/02_cache/episodes_v2/sequences_pairs_trailing_spot.rds
#   (02_models/02_train_transformer.R --spot).
# --wide (2026-11-30, spacing grid on the screen-spot model) reads the wide trailing cache
#   (zz_Archive/49_wide_history_cache.R, frames from -4.4 s) and writes sequences_pairs_trailing_wide_spot.rds,
#   for histories longer than 1.6 s.
## ═════════════════════════════════════════════════════════════════════════════

# Repository root, three folders above this script
source_root <- function() {
  args <- commandArgs(FALSE)
  script <- sub("^--file=", "", grep("^--file=", args, value = TRUE))
  normalizePath(file.path(dirname(normalizePath(script)), "..", "..", ".."), winslash = "/")
}
root <- source_root()

# Packages, helpers and the episode cache folder
suppressPackageStartupMessages(library(data.table))
scripts <- file.path(root, "screen_coverage", "01_scripts")
source(file.path(scripts, "R", "past_only.R"))
source(file.path(scripts, "R", "pair_geometry.R"))
source(file.path(scripts, "R", "screen_spot.R"))
ep_dir <- file.path(root, "screen_coverage", "02_cache", "episodes_v2")





## ═════════════════════════════════════════════════════════════════════════════
## 01 - BUILD ------------------------------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

# Input and output names, wide or standard history
WIDE <- "--wide" %in% commandArgs(TRUE)
in_name <- if (WIDE) "sequences_pairs_trailing_wide.rds" else "sequences_pairs_trailing.rds"
out_name <- if (WIDE) "sequences_pairs_trailing_wide_spot.rds" else "sequences_pairs_trailing_spot.rds"

# Read the trailing cache and add the screen-spot channels
SQ <- readRDS(file.path(ep_dir, in_name))
stopifnot(identical(SQ$motion, "trailing"))
sp <- spot_channels(SQ$base, SQ$base_offs, SQ$vlag)
base <- sp$base
stopifnot(!anyNA(base))
cat("Screens with a spot:", sum(!is.na(sp$spot$spot_x)), "of", nrow(sp$spot), "· screener untracked at the pick frame:",
    sum(!sp$spot$screener_tracked_at_pick), "\n")
# At the pick frame the spot is the screener, so each new channel equals its screener-relative twin there.
b0 <- match(0L, SQ$base_offs)
pres <- base[, b0, , "present"] == 1 & matrix(base[, b0, 2, "present"] == 1, nrow(base), 10L)
same0 <- function(a, b) max(abs(base[, b0, , a] - base[, b0, , b])[pres])
chk <- c(lvl_s = same0("lvl_s", "lvl"), rel_sx = same0("rel_sx", "rel_x"), rel_sy = same0("rel_sy", "rel_y"),
         lvl_max = same0("lvl_max", "lvl"), lvl_min = same0("lvl_min", "lvl"))
print(round(chk, 6))
stopifnot(all(chk < 1e-6))





## ═════════════════════════════════════════════════════════════════════════════
## 02 - SAVE -------------------------------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

SQ2 <- SQ
SQ2$base <- base
SQ2$feats <- dimnames(base)[[4]]
SQ2$flip <- c(SQ$flip, SPOT_FLIP)
SQ2$masked <- c(SQ$masked, SPOT_MASKED)
SQ2$spot_version <- SPOT_VERSION
SQ2$spot <- cbind(data.table(screen = SQ$screen_ids), sp$spot)
saveRDS(SQ2, file.path(ep_dir, out_name))

# Tavares on pick-184439-4-161 (screener's defender, row 4).
k <- match("pick-184439-4-161", SQ$screen_ids)
offs <- c(-25L, -10L, 0L, 10L, 15L, 20L, 24L, 25L, 30L, 35L)
bb <- match(offs, SQ$base_offs)
fb <- function(f) round(base[k, bb, 4, f], 2)
print(data.table(t = offs / 25, screen_set = fb("screen_set"), lvl = fb("lvl"), lvl_s = fb("lvl_s"), lvl_max = fb("lvl_max"),
                 lvl_h = fb("lvl_h"), lvl_hold = fb("lvl_hold"), to_p_d = fb("to_p_d"), to_s_d = fb("to_s_d")))
cat("Wrote", out_name, "·", length(SQ2$feats), "channels\n")
