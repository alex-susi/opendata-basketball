## ═════════════════════════════════════════════════════════════════════════════
# Screen coverage, 01_inputs/09: trailing motion inputs for B2 (experiment, 2026-11-28).
#   Rscript screen_coverage/01_scripts/01_inputs/09_trailing_motion.R
#
# The live model (B2) measures every player's velocity over the last 0.2 s and his acceleration and turn between two
#   back-to-back 0.2 s velocities.
# The site (web/src/lib/motion.ts) uses shorter spans.
# This builds B2's history cache with the site's spans made past-only, on the same raw positions
#   (no position averaging):
#   velocity     over the last 2 frames (0.08 s), speed capped at 35 ft/s keeping the direction
#   acceleration speed now minus speed 4 frames (0.16 s) earlier, over 0.16 s, capped at ±40 ft/s²
#   turn         angle between the velocity now and the velocity 4 frames earlier
#   level speed  change in level over the last 2 frames
#   present      positions now, 2, 4 and 6 frames earlier all exist
#   pair speeds  B2's relative velocity and closing speed over the last 2 frames
# Every other input (positions, relative positions, hoop distance, level, level hold, context,
#   the 12 position inputs) is unchanged.
# History spacing stays 9 steps 0.2 s apart, so this tests the input change alone.
#
# Checks · the step rules still rebuild the cached live histories exactly · position-only features are unchanged ·
#   the new values match raw tracking on sampled frames · toy players (steady run, steady speed-up, 90° cut,
#   a jump past the caps) give the expected numbers · values at a frame ignore every later frame.
#
# Writes screen_coverage/02_cache/episodes_v2/sequences_pairs_trailing.rds and
#   screen_coverage/03_outputs/experiments_motion/checks.csv.
# Training: 02_models/02_train_transformer.R ... --pairs --motion=trailing (docs/project/coverage_experiments.md).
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
scripts <- file.path(root, "screen_coverage", "01_scripts")
source(file.path(scripts, "R", "past_only.R"))
source(file.path(scripts, "R", "pair_geometry.R"))
ep_dir <- file.path(root, "screen_coverage", "02_cache", "episodes_v2")
out_dir <- file.path(root, "screen_coverage", "03_outputs", "experiments_motion")
dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)

# Each check is printed and kept in one table
TOL <- 1e-9
checks <- data.table(check = character(), value = numeric(), pass = logical())
note <- function(chk, v, ok) {
  checks <<- rbind(checks, data.table(check = chk, value = v, pass = ok))
  cat(sprintf("%-70s %10.3g  %s\n", chk, v, if (ok) "pass" else "FAIL"))
}





## ═════════════════════════════════════════════════════════════════════════════
## 01 - RAW POSITIONS ----------------------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

# The episode screens and their ten-player rosters as cached by 01_inputs/07_episode_predictions.R.
SQ <- readRDS(file.path(ep_dir, "sequences.rds"))
SQP <- readRDS(file.path(ep_dir, "sequences_pairs.rds"))
RW <- readRDS(file.path(ep_dir, "rows.rds"))
stopifnot(identical(SQ$screen_ids, RW$P$id), identical(SQP$screen_ids, RW$P$id), identical(SQ$rules, PAST_ONLY_RULES),
          SQ$step == SEQ_STEP)

# Screens and the offsets needed for the trailing differences
P <- RW$P
NS <- nrow(P)
BASE_OFFS <- SQ$base_offs
POS_OFFS <- (min(BASE_OFFS) - 2L * SEQ_STEP):max(BASE_OFFS)
bundle <- function(g) readRDS(file.path(root, "web", "cache", "explore", sprintf("bundle_%d.rds", g)))

# Ten players' positions at every offset, game by game
PX <- PY <- array(NA_real_, c(NS, length(POS_OFFS), 10L))
for (g in sort(unique(P$game_id))) {
  s <- which(P$game_id == g)
  pos <- ten_player_positions(bundle(g), P[s], SQ$roster[s, , drop = FALSE], POS_OFFS)
  PX[s, , ] <- pos$PX
  PY[s, , ] <- pos$PY
}





## ═════════════════════════════════════════════════════════════════════════════
## 02 - BOTH RULE SETS ---------------------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

# The step rules must rebuild the live cache exactly (the refactor of sequence_base changed nothing).
base_step <- sequence_base(PX, PY, POS_OFFS, BASE_OFFS, SEQ_STEP)
d_live <- max(abs(base_step - SQ$base))
note("step rules rebuild the cached live histories", d_live, d_live < TOL)
base_tr <- sequence_base(PX, PY, POS_OFFS, BASE_OFFS, SEQ_STEP, motion = "trailing")
stopifnot(!anyNA(base_tr))

# Position-only features are the same wherever a player is present under both rules.
both <- base_step[, , , "present"] == 1 & base_tr[, , , "present"] == 1
same_feats <- c("x", "y", "rel_x", "rel_y", "rel_h_x", "rel_h_y", "hoop_dist", "lvl", "lvl_hold")
d_same <- max(vapply(same_feats, function(f) max(abs(base_step[, , , f][both] - base_tr[, , , f][both])), 0))
note("position-only features unchanged where present under both", d_same, d_same < TOL)
gained <- sum(base_tr[, , , "present"] == 1 & base_step[, , , "present"] == 0)
lost <- sum(base_tr[, , , "present"] == 0 & base_step[, , , "present"] == 1)
# The two rules read different earlier frames (2, 4, 6 back against 5 and 10 back),
#   so either can lose a player the other keeps.
# Reported only, with no pass condition.
note("player-frames present only under trailing", gained, TRUE)
note("player-frames present only under step", lost, TRUE)

# Share of player-frames held at the speed and acceleration caps
n_speed_cap <- sum(base_tr[, , , "speed"] >= TRAIL_MAX_SPEED - 1e-9 & base_tr[, , , "present"] == 1)
n_acc_cap <- sum(abs(base_tr[, , , "accel"]) >= TRAIL_MAX_ACCEL - 1e-9 & base_tr[, , , "present"] == 1)
n_pres <- sum(base_tr[, , , "present"] == 1)
note("share of present player-frames at the speed cap", n_speed_cap / n_pres, TRUE)
note("share of present player-frames at the acceleration cap", n_acc_cap / n_pres, TRUE)





## ═════════════════════════════════════════════════════════════════════════════
## 03 - AGAINST RAW TRACKING ---------------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

# 60 sampled present player-frames, each value recomputed from pos_past at the frame and 2, 4, 6 frames back.
set.seed(46)
cand <- which(base_tr[, , , "present"] == 1, arr.ind = TRUE)
pick <- cand[sample(nrow(cand), 60), , drop = FALSE]
raw_err <- 0
for (r in seq_len(nrow(pick))) {
  # Screen, frame and player of this sample
  i <- pick[r, 1]
  b <- pick[r, 2]
  j <- pick[r, 3]
  B <- bundle(P$game_id[i])

  # Player and screener at the frame and 2, 4, 6 frames back
  fr <- P$f0[i] + BASE_OFFS[b] - c(0L, 2L, 4L, 6L)
  q <- pos_past(B, fr, rep(SQ$roster[i, j], 4))
  s <- pos_past(B, fr, rep(SQ$roster[i, 2], 4))

  # Velocity and speed over the last 2 frames and 4 frames earlier
  v0 <- c(q$x[1] - q$x[2], q$y[1] - q$y[2]) * FPS / 2
  v4 <- c(q$x[3] - q$x[4], q$y[3] - q$y[4]) * FPS / 2
  sp0 <- min(sqrt(sum(v0^2)), 35)
  sp4 <- min(sqrt(sum(v4^2)), 35)

  # Level against the screener, then the expected values
  lv <- function(k) hoop_dist(q$x[k], q$y[k]) - hoop_dist(s$x[k], s$y[k])
  want <- c(vx = v0[1], vy = v0[2], speed = sp0, accel = max(-40, min(40, (sp0 - sp4) * FPS / 4)),
            lvl_v = (lv(1) - lv(2)) * FPS / 2)
  if (sqrt(sum(v0^2)) <= 35) raw_err <- max(raw_err, abs(want - base_tr[i, b, j, names(want)]))
}
note("velocity, speed, acceleration, level speed match raw tracking (60 frames)", raw_err, raw_err < 1e-6)





## ═════════════════════════════════════════════════════════════════════════════
## 04 - TOY PLAYERS ------------------------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

# One screen, ten players.
# Row 1 is the test player and the screener (row 2) stands still at the origin.
toy <- function(fx, fy) {
  # 21 frames of the test path for player 1, others parked at x = 10
  offs <- -20:0
  ax <- array(0, c(1L, length(offs), 10L))
  ay <- array(0, c(1L, length(offs), 10L))
  t <- offs / FPS
  ax[1, , 1] <- fx(t)
  ay[1, , 1] <- fy(t)
  ax[1, , 3:10] <- 10
  sequence_base(ax, ay, offs, 0L, SEQ_STEP, motion = "trailing")[1, 1, 1, ]
}

# A straight run at constant speed
run <- toy(function(t) 20 + 12 * t, function(t) 0 * t)
note("steady 12 ft/s run · speed 12, acceleration 0, turn 0", max(abs(run[c("speed", "accel", "turn")] - c(12, 0, 0))),
     isTRUE(all.equal(unname(run[c("speed", "accel", "turn")]), c(12, 0, 0))))
# Speed grows 10 ft/s every second: x = 20 + 4 t + 5 t^2 (velocity 4 + 10 t), so speed over the last 2 frames is 4 + 10
#   (t - 0.04) and the acceleration between it and the one 4 frames back is exactly 10.
up <- toy(function(t) 20 + 4 * t + 5 * t^2, function(t) 0 * t)
note("steady speed-up of 10 ft/s² · acceleration 10", abs(up[["accel"]] - 10), abs(up[["accel"]] - 10) < 1e-9)
# A 90° cut 3 frames ago: running +x at 10 ft/s, then +y at 10 ft/s.
cut_x <- function(t) 20 + 10 * pmin(t, -3 / FPS)
cut_y <- function(t) 10 * pmax(t + 3 / FPS, 0)
cu <- toy(cut_x, cut_y)
note("90° cut 3 frames ago · turn 90", abs(cu[["turn"]] - 90), abs(cu[["turn"]] - 90) < 1e-9)
# A 3 ft tracking jump at the frame: 37.5 ft/s over 2 frames, capped at 35 with the direction kept.
jp <- toy(function(t) 20 + 3 * (t >= 0), function(t) 0 * t)
note("3 ft jump · speed capped at 35, vx 35, acceleration capped at 40",
     max(abs(jp[c("speed", "vx", "accel")] - c(35, 35, 40))), isTRUE(all.equal(unname(jp[c("speed", "vx", "accel")]), c(35, 35, 40))))





## ═════════════════════════════════════════════════════════════════════════════
## 05 - PAST-ONLY AND PAIRS ----------------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

# Scrambling every position after the screen frame leaves the values at and before it unchanged.
b0 <- match(0L, BASE_OFFS)
k0 <- match(0L, POS_OFFS)
later <- (k0 + 1L):length(POS_OFFS)
# Swap every later frame with another screen's
sx <- PX
sy <- PY
perm <- sample(NS)
sx[, later, ] <- PX[perm, later, ]
sy[, later, ] <- PY[perm, later, ]

# Rebuild and compare the frames up to the screen
bs <- sequence_base(sx, sy, POS_OFFS, BASE_OFFS, SEQ_STEP, motion = "trailing")
dpo <- max(abs(bs[, 1:b0, , ] - base_tr[, 1:b0, , ]))
note("values up to a frame ignore every later frame", dpo, dpo == 0)
rm(sx, sy, bs)

pc <- pair_channels(base_tr, TRAIL_VLAG)
# Closing speed against raw coordinates: handler and his defender now and 2 frames back.
pk <- sample(which(pc[, , 3, "to_h_ok"] == 1), 40)
perr <- 0
for (e in pk) {
  # Screen and frame of this sample
  i <- (e - 1L) %% NS + 1L
  b <- (e - 1L) %/% NS + 1L
  B <- bundle(P$game_id[i])

  # Handler and his defender now and 2 frames back
  fr <- P$f0[i] + BASE_OFFS[b] - c(0L, TRAIL_VLAG)
  h <- pos_past(B, fr, rep(P$H[i], 2))
  d <- pos_past(B, fr, rep(P$BD[i], 2))

  # Gap from the cached distance and closing speed
  dn <- sqrt((h$x[1] - d$x[1])^2 + (h$y[1] - d$y[1])^2)
  db <- sqrt((h$x[2] - d$x[2])^2 + (h$y[2] - d$y[2])^2)
  perr <- max(perr, abs(dn - pc[i, b, 3, "to_h_d"]), abs((db - dn) * FPS / TRAIL_VLAG - pc[i, b, 3, "to_h_close"]))
}
note("pair distance and closing speed match raw coordinates (40 frames)", perr, perr < 1e-6)
# Pair positions and distances are position-only, so they match B2's cache wherever the pair is present under both.
d_pd <- 0
for (pre in c("to_h_", "to_s_")) {
  ok <- pc[, , , paste0(pre, "ok")] == 1 & SQP$base[, , , paste0(pre, "ok")] == 1
  for (s in c("x", "y", "d")) {
    f <- paste0(pre, s)
    d_pd <- max(d_pd, abs(pc[, , , f][ok] - SQP$base[, , , f][ok]))
  }
}
note("pair positions and distances unchanged where both are present", d_pd, d_pd < TOL)





## ═════════════════════════════════════════════════════════════════════════════
## 06 - SAVE -------------------------------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

fwrite(checks, file.path(out_dir, "checks.csv"))
if (!all(checks$pass)) stop("A check failed: nothing saved")

# Stack the movement and pair channels and save
nb <- dim(base_tr)
SQ2 <- SQP
SQ2$base <- array(c(base_tr, pc), c(nb[1:3], nb[4] + length(PAIR_FEATS)),
                  dimnames = list(NULL, NULL, NULL, c(SQ$feats, PAIR_FEATS)))
SQ2$motion <- "trailing"
SQ2$motion_version <- TRAIL_VERSION
SQ2$vlag <- TRAIL_VLAG
SQ2$made <- format(Sys.time())
saveRDS(SQ2, file.path(ep_dir, "sequences_pairs_trailing.rds"))
cat(sprintf("Saved trailing B2 cache · %s\n", paste(dim(SQ2$base), collapse = " x ")))
