## ═════════════════════════════════════════════════════════════════════════════
# Screen coverage, step 49: a wider trailing history cache for the spacing and length experiment (2026-11-28).
#   Rscript screen_coverage/01_scripts/49_wide_history_cache.R
#
# The trailing cache (46_trailing_motion.R) stores every frame from -3.6 s around the pick frame, so a history
# reaching back 1.6 s from the earliest row (-2 s) fits and a longer one does not. This rebuilds the same cache with
# the stored frames starting REACH frames earlier, so a 2.4 s history fits from -2 s.
#
# Every input follows the same trailing rules on the same raw positions. One value changes on the old frames · level
# hold counts how long a player has stayed on one side of the screener's level (capped at 1.6 s) and starts at 0 on
# the first stored frame. Starting earlier lets it carry over from before -3.6 s, so it can differ on the first
# 1.6 s of the old frames (-3.6 to -2 s) and is identical from -2 s on.
#
# Checks · on the old frames every input other than level hold equals the trailing cache · level hold equals it from
# -2 s on · values at a frame ignore every later frame.
#
# Writes screen_coverage/02_cache/episodes_v2/sequences_pairs_trailing_wide.rds and
# screen_coverage/03_outputs/experiments_spacing/wide_cache_checks.csv.
## ═════════════════════════════════════════════════════════════════════════════

source_root <- function() {
  args <- commandArgs(FALSE)
  script <- sub("^--file=", "", grep("^--file=", args, value = TRUE))
  normalizePath(file.path(dirname(normalizePath(script)), "..", "..", ".."), winslash = "/")
}
root <- source_root()
suppressPackageStartupMessages(library(data.table))
scripts <- file.path(root, "screen_coverage", "01_scripts")
source(file.path(scripts, "R", "past_only.R"))
source(file.path(scripts, "R", "pair_geometry.R"))
ep_dir <- file.path(root, "screen_coverage", "02_cache", "episodes_v2")
out_dir <- file.path(root, "screen_coverage", "03_outputs", "experiments_spacing")
dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)
REACH <- 20L                                   # extra stored frames before the trailing cache's first (0.8 s)
TOL <- 1e-9
checks <- data.table(check = character(), value = numeric(), pass = logical())
note <- function(chk, v, ok) {
  checks <<- rbind(checks, data.table(check = chk, value = v, pass = ok))
  cat(sprintf("%-70s %10.3g  %s\n", chk, v, if (ok) "pass" else "FAIL"))
}





## ═════════════════════════════════════════════════════════════════════════════
## 01 - RAW POSITIONS ----------------------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

TR <- readRDS(file.path(ep_dir, "sequences_pairs_trailing.rds"))
RW <- readRDS(file.path(ep_dir, "rows.rds"))
stopifnot(identical(TR$screen_ids, RW$P$id), identical(TR$rules, PAST_ONLY_RULES), identical(TR$motion_version, TRAIL_VERSION))
P <- RW$P
NS <- nrow(P)
BASE_OFFS <- (min(TR$base_offs) - REACH):max(TR$base_offs)
POS_OFFS <- (min(BASE_OFFS) - 2L * SEQ_STEP):max(BASE_OFFS)
bundle <- function(g) readRDS(file.path(root, "web", "cache", "explore", sprintf("bundle_%d.rds", g)))
PX <- PY <- array(NA_real_, c(NS, length(POS_OFFS), 10L))
for (g in sort(unique(P$game_id))) {
  s <- which(P$game_id == g)
  pos <- ten_player_positions(bundle(g), P[s], TR$roster[s, , drop = FALSE], POS_OFFS)
  PX[s, , ] <- pos$PX
  PY[s, , ] <- pos$PY
}
cat(sprintf("Stored frames %d to %d (%.1f s to %+.1f s)\n", min(BASE_OFFS), max(BASE_OFFS), min(BASE_OFFS) / FPS, max(BASE_OFFS) / FPS))





## ═════════════════════════════════════════════════════════════════════════════
## 02 - BUILD AND CHECK --------------------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

base <- sequence_base(PX, PY, POS_OFFS, BASE_OFFS, SEQ_STEP, motion = "trailing")
stopifnot(!anyNA(base))
pc <- pair_channels(base, TRAIL_VLAG)
nb <- dim(base)
wide <- array(c(base, pc), c(nb[1:3], nb[4] + length(PAIR_FEATS)), dimnames = list(NULL, NULL, NULL, c(dimnames(base)[[4]], PAIR_FEATS)))
stopifnot(identical(dimnames(wide)[[4]], dimnames(TR$base)[[4]]))

# On the old frames, every input but level hold equals the trailing cache.
old <- match(TR$base_offs, BASE_OFFS)
others <- setdiff(dimnames(wide)[[4]], "lvl_hold")
d_other <- max(abs(wide[, old, , others] - TR$base[, , , others]))
note("every input but level hold equals the trailing cache on its frames", d_other, d_other < TOL)
# Level hold equals it from -2 s on (1.6 s of run-in in both caches) and may differ before.
from <- which(TR$base_offs >= min(TR$base_offs) + round(SEQ_HOLD_CAP * FPS))
d_hold <- max(abs(wide[, old[from], , "lvl_hold"] - TR$base[, from, , "lvl_hold"]))
note("level hold equals the trailing cache from -2 s on", d_hold, d_hold < TOL)
early <- setdiff(seq_along(TR$base_offs), from)
n_diff <- sum(abs(wide[, old[early], , "lvl_hold"] - TR$base[, early, , "lvl_hold"]) > TOL)
note("level-hold values that differ before -2 s (longer run-in)", n_diff, TRUE)

# Values at a frame ignore every later frame (scramble everything after the pick frame).
set.seed(49)
b0 <- match(0L, BASE_OFFS)
later <- (match(0L, POS_OFFS) + 1L):length(POS_OFFS)
sx <- PX
sy <- PY
perm <- sample(NS)
sx[, later, ] <- PX[perm, later, ]
sy[, later, ] <- PY[perm, later, ]
bs <- sequence_base(sx, sy, POS_OFFS, BASE_OFFS, SEQ_STEP, motion = "trailing")
dpo <- max(abs(bs[, 1:b0, , ] - base[, 1:b0, , ]))
note("values up to a frame ignore every later frame", dpo, dpo == 0)
rm(sx, sy, bs)





## ═════════════════════════════════════════════════════════════════════════════
## 03 - HISTORIES AT EACH GRID SETTING -----------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

# For every setting of the experiment (frames between moments, moments counting now), seq_history must hand the model
# the stored values at now, now - spacing, ... for 500 sampled rows, the earliest row must fit, and step 1 must be the
# live model's own "now" step. The 1.6 s and shorter settings read the trailing cache, the 2.4 s setting this one.
GRID <- data.table(spacing = c(5L, 2L, 1L, 5L, 2L, 1L, 5L), moments = c(9L, 21L, 41L, 5L, 11L, 5L, 13L))
GRID[, lookback := (moments - 1L) * spacing]
X <- RW$X
set.seed(4949)
smp <- sample(nrow(X), 500)
smp[1] <- which.min(X$off)
for (k in seq_len(nrow(GRID))) {
  g <- GRID[k]
  S <- if (g$lookback > 40L) list(base = wide, base_offs = BASE_OFFS) else TR
  fits <- min(X$off) - g$lookback >= min(S$base_offs)
  flat <- matrix(S$base, nrow = NS * length(S$base_offs))
  h <- seq_history(flat, NS, X$idx[smp], X$off[smp], g$moments, S$base_offs, g$spacing, TR$feats, TR$flip)
  # Direct read of the stored values, mirrored the same way (screener on the + side at now).
  err <- 0
  for (i in seq_along(smp)[1:60]) {
    r <- smp[i]
    b <- match(X$off[r] - (seq_len(g$moments) - 1L) * g$spacing, S$base_offs)
    v <- S$base[X$idx[r], b, , , drop = TRUE]                          # [moments, 10, features]
    sg <- if (S$base[X$idx[r], b[1], 2, "y"] < 0) -1 else 1
    v[, , TR$feats %in% TR$flip] <- v[, , TR$feats %in% TR$flip] * sg
    err <- max(err, abs(aperm(v, c(2, 1, 3)) - h[i, , , ]))
  }
  live_now <- seq_history(matrix(TR$base, nrow = NS * length(TR$base_offs)), NS, X$idx[smp], X$off[smp], 1L, TR$base_offs,
                          SEQ_STEP, TR$feats, TR$flip)
  d_now <- max(abs(h[, , 1, , drop = FALSE] - live_now))
  note(sprintf("%2d moments every %d frames (%.2f s): fits, matches stored values, same now step", g$moments, g$spacing,
               g$lookback / FPS), max(err, d_now), fits && err < TOL && d_now < TOL)
}





## ═════════════════════════════════════════════════════════════════════════════
## 04 - SAVE -------------------------------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

fwrite(checks, file.path(out_dir, "wide_cache_checks.csv"))
if (!all(checks$pass)) stop("A check failed: nothing saved")
SQ2 <- TR
SQ2$base <- wide
SQ2$base_offs <- BASE_OFFS
SQ2$reach <- REACH
SQ2$made <- format(Sys.time())
saveRDS(SQ2, file.path(ep_dir, "sequences_pairs_trailing_wide.rds"))
cat(sprintf("Saved wide trailing cache · %s\n", paste(dim(SQ2$base), collapse = " x ")))
