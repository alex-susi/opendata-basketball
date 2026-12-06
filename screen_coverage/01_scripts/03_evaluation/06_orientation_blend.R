## ═════════════════════════════════════════════════════════════════════════════
# Screen coverage, 03_evaluation/06: blend live's two orientations near the middle of the floor (owner, 2026-11-29).
#   Rscript screen_coverage/01_scripts/03_evaluation/06_orientation_blend.R --game=<id> [--threads=4]
#   Rscript screen_coverage/01_scripts/03_evaluation/06_orientation_blend.R --summarise
#
# Live mirrors every history so the screener is on the y >= 0 side at the prediction frame.
# When he crosses the middle, every left/right input flips in one frame and the prediction jumps
#   (7-9 points on average on those frames).
# Here nothing is retrained.
# The live networks (02_cache/tf/, four starts per held-out game) are rerun on each game's own eligible episode rows
#   twice, with the court as turned for the attack (as turned) and mirrored,
#   and the two joint forecasts are blended by the screener's own y at the prediction frame:
#   weight on as turned = 0.5 + y / (2 tau), held between 0 and 1
# Beyond tau feet from the middle the prediction is exactly live's.
# At the middle it is half and half.
# Candidates tau = 1, 2, 3, 4 and 6 ft.
#
# The rule, written in docs/project/coverage_experiments.md before any result was seen ·
#   the chosen width is the smallest tau whose mean prediction change on screener-crossing frames is at most twice that
#   on other frames, for both defenders.
# It can replace live if its main curve, -2 s to -1 s and after-screen windows are each no worse than live by more than
#   start noise (0.006, trailing B2 starts 5-8 against 1-4).
#
# --game writes 02_cache/experiments/orientation_blend/both_<game>.rds and checks that picking the side live picks gives
#   live's saved forecasts. --summarise writes screen_coverage/03_outputs/orientation_blend/ (windows.csv, by_time.csv,
#   jumps.csv, plays.csv, verdict.csv, rerun_check.csv).
## ═════════════════════════════════════════════════════════════════════════════

# Repository root, three folders above this script
source_root <- function() {
  args <- commandArgs(FALSE)
  script <- sub("^--file=", "", grep("^--file=", args, value = TRUE))
  normalizePath(file.path(dirname(normalizePath(script)), "..", "..", ".."), winslash = "/")
}
root <- source_root()

# Packages and helpers
suppressPackageStartupMessages(library(data.table))
scripts <- file.path(root, "screen_coverage", "01_scripts")
source(file.path(scripts, "R", "past_only.R"))
source(file.path(scripts, "R", "window_weights.R"))

# Reader for --name and --name=value options
arg <- function(name, default = NA_character_) {
  hit <- grep(paste0("^--", name, "(=|$)"), commandArgs(TRUE), value = TRUE)
  if (!length(hit)) return(default)
  sub(paste0("^--", name, "=?"), "", hit[1])
}

# Folders
cache_dir <- file.path(root, "screen_coverage", "02_cache")
ep_dir <- file.path(cache_dir, "episodes_v2")
tf_dir <- file.path(cache_dir, "tf")
run_dir <- file.path(cache_dir, "experiments", "coverage_product")
both_dir <- file.path(cache_dir, "experiments", "orientation_blend")
out_dir <- file.path(root, "screen_coverage", "03_outputs", "orientation_blend")
dir.create(both_dir, recursive = TRUE, showWarnings = FALSE)
dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)

# One game per run (--game), the blend widths tried, bootstrap draws and two example plays
GAME <- arg("game")
TAUS <- c(1, 2, 3, 4, 6)
REPS <- 2000L
PLAYS <- c("pick-184439-4-161", "pick-188630-1-12")





## ═════════════════════════════════════════════════════════════════════════════
## 01 - ONE GAME: BOTH ORIENTATIONS --------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

if (!is.na(GAME)) {
  # One game: its rows, caches and the live fold file
  source(file.path(scripts, "R", "seq_transformer.R"))
  torch_set_num_threads(as.integer(arg("threads", "4")))
  g <- as.integer(GAME)
  RW <- readRDS(file.path(ep_dir, "rows.rds"))
  SQ <- readRDS(file.path(ep_dir, "sequences_pairs_trailing.rds"))
  POSE <- readRDS(file.path(ep_dir, "positions.rds"))
  stopifnot(identical(SQ$screen_ids, RW$P$id), identical(POSE$screen_ids, RW$P$id))
  o <- readRDS(file.path(tf_dir, sprintf("seqheads_%d.rds", g)))
  e <- o$episodes
  X <- RW$X

  # Eligible rows and the live forecasts on them
  rows <- e$rows[X$eligible[e$rows]]
  live_prob <- e$prob[match(rows, e$rows), ]

  # The fold's networks
  nets <- lapply(file.path(tf_dir, basename(o$nets)), torch_load)
  for (n in nets) n$eval()
  # The live networks read the trailing cache without turn (o$norm$feats).
  keep <- match(o$norm$feats, SQ$feats)
  stopifnot(!anyNA(keep), identical(o$k_steps, 9L))
  flip <- intersect(SQ$flip, o$norm$feats)
  NS <- dim(SQ$base)[1]
  flat <- matrix(SQ$base, nrow = NS * dim(SQ$base)[2])
  # As turned: no mirroring.
  # Mirrored: every mirrored channel's sign reversed.
  H <- seq_history(flat, NS, X$idx[rows], X$off[rows], o$k_steps, SQ$base_offs, SQ$step, SQ$feats, character(0))[, , , keep, drop = FALSE]
  Hm <- H
  for (f in match(flip, o$norm$feats)) Hm[, , , f] <- -Hm[, , , f]

  # Context and position groups
  C <- SQ$ctx[rows, , drop = FALSE]
  pa <- POSE$pos[[as.character(g)]]
  S <- do.call(cbind, lapply(1:4, function(s) pa[X$idx[rows], s, , drop = TRUE]))

  # Average the networks' forecasts, 2,000 rows at a time
  pred <- function(h) {
    out <- lapply(split(seq_along(rows), ceiling(seq_along(rows) / 2000)), function(r) {
      xt <- standardise_history(h[r, , , , drop = FALSE], o$norm)
      ct <- torch_tensor(scale(C[r, , drop = FALSE], o$norm$cmu, o$norm$csd))
      st <- torch_tensor(S[r, , drop = FALSE])
      Reduce(`+`, lapply(nets, function(m) as_array(with_no_grad(joint_logp(m(xt, ct, st))$exp())))) / length(nets)
    })
    do.call(rbind, out)
  }

  # Both sides
  p_turned <- pred(H)
  p_mirror <- pred(Hm)
  # The screener's own y at the prediction frame, as turned (0 when he is untracked, as in the cache).
  scr_y <- SQ$base[cbind(X$idx[rows], match(X$off[rows], SQ$base_offs), 2L, match("y", SQ$feats))]

  # The side the live model reads must reproduce its forecasts
  live_side <- ifelse(scr_y < 0, 2L, 1L)
  p_pick <- ifelse(matrix(live_side == 1L, length(rows), 5), p_turned, p_mirror)
  check <- data.table(game = g, rows = length(rows), max_abs_diff = max(abs(p_pick - live_prob)))
  print(check)

  # Save this game and stop
  saveRDS(list(game = g, rows = rows, p_turned = p_turned, p_mirror = p_mirror, scr_y = scr_y, live_prob = live_prob,
               check = check, nets = o$nets),
          file.path(both_dir, sprintf("both_%d.rds", g)))
  quit(save = "no")
}





## ═════════════════════════════════════════════════════════════════════════════
## 02 - SUMMARISE: THE BLENDS AGAINST LIVE -------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

# All games: the episode forecasts and rows
PR <- readRDS(file.path(ep_dir, "predictions.rds"))
RW <- readRDS(file.path(ep_dir, "rows.rds"))
SQ <- readRDS(file.path(ep_dir, "sequences_pairs_trailing.rds"))
D <- copy(PR$rows)
stopifnot(identical(D$id, RW$X$id), identical(D$off, RW$X$off))

# Each game's file, checked against the live model
D[, y := match(call, PR$calls)]
GAMES <- sort(unique(D$game_id))
files <- file.path(both_dir, sprintf("both_%d.rds", GAMES))
if (!all(file.exists(files))) stop("Missing games: ", paste(GAMES[!file.exists(files)], collapse = ", "))
B <- lapply(files, readRDS)
check <- rbindlist(lapply(B, `[[`, "check"))
stopifnot(all(check$max_abs_diff < 1e-5))

# Both sides, the screener's y and the live forecasts, stacked
rows <- unlist(lapply(B, `[[`, "rows"))
TURNED <- do.call(rbind, lapply(B, `[[`, "p_turned"))
MIRROR <- do.call(rbind, lapply(B, `[[`, "p_mirror"))
SY <- unlist(lapply(B, `[[`, "scr_y"))
LIVE <- do.call(rbind, lapply(B, `[[`, "live_prob"))
# Every model as a full-length matrix over D (eligible rows filled, others NA).
full <- function(Pm) {
  M <- matrix(NA_real_, nrow(D), 5)
  M[rows, ] <- Pm
  M
}
# Turned weight 0.5 + y / (2 tau), held in [0, 1]
blend <- function(tau) {
  w <- pmin(1, pmax(0, .5 + SY / (2 * tau)))
  TURNED * w + MIRROR * (1 - w)
}
PROB <- c(list(live = full(LIVE)), setNames(lapply(TAUS, function(t) full(blend(t))), paste0("tau_", TAUS)))
# Start noise from the trailing restarts, as in zz_Archive/53_mirror_hold_compare.R.
load_run <- function(r) {
  M <- matrix(NA_real_, nrow(D), 5)
  for (g in GAMES) {
    o <- readRDS(file.path(run_dir, r, sprintf("seqheads_%d.rds", g)))
    M[o$rows, ] <- o$prob
  }
  M
}

# Two restarts of the trailing model
PROB$trailing <- load_run("b2_trailing_s1-4")
PROB$trailing_s5_8 <- load_run("b2_trailing_s5-8")

# Losses and paired windows, as in zz_Archive/53_mirror_hold_compare.R.
BH <- list(over = 1:2, under = 3:4, switch = 5L)
SC <- list(show = c(1L, 4L), drop = 2:3, switch = 5L)

# Log loss of one defender's part
group_ll <- function(Pm, y, groups) {
  G <- sapply(groups, function(k) rowSums(Pm[, k, drop = FALSE]))
  g <- vapply(y, function(v) which(vapply(groups, function(k) v %in% k, logical(1))), 1L)
  -log(pmax(G[cbind(seq_along(y), g)], 1e-12))
}

# Loss per eligible row: full coverage, ball defender and big
EL <- which(D$eligible)
LOSS <- lapply(PROB, function(Pm) {
  out <- data.table(joint = rep(NA_real_, nrow(D)), bh = NA_real_, scr = NA_real_)
  out[EL, joint := -log(pmax(Pm[cbind(EL, D$y[EL])], 1e-12))]
  out[EL, bh := group_ll(Pm[EL, , drop = FALSE], D$y[EL], BH)]
  out[EL, scr := group_ll(Pm[EL, , drop = FALSE], D$y[EL], SC)]
  out
})

# Mean difference with a game bootstrap interval, and games where it is worse
boot_diff <- function(d, g) {
  set.seed(1)
  gs <- tapply(d, g, sum)
  gn <- tapply(d, g, length)
  b <- replicate(REPS, {
    k <- sample(names(gs), length(gs), TRUE)
    sum(gs[k]) / sum(gn[k])
  })
  list(diff = mean(d), lo = unname(quantile(b, .025)), hi = unname(quantile(b, .975)),
       games_worse = sum(tapply(d, g, mean) > 0))
}

# One model against another over a window, each screen averaged first
pair_window <- function(w, a, b, measure) {
  d <- data.table(id = D$id, game_id = D$game_id, w = w, la = LOSS[[a]][[measure]], lb = LOSS[[b]][[measure]])[w > 0]
  s <- d[, .(game_id = game_id[1], va = sum(w * la) / sum(w), vb = sum(w * lb) / sum(w)), by = id]
  c(list(screens = nrow(s), a = mean(s$va), b = mean(s$vb)), boot_diff(s$va - s$vb, s$game_id))
}

# Windows to compare
W <- list(main = fifelse(D$eligible, window_weight(D$off, "main"), 0),
          before_marker = as.numeric(D$eligible & D$off %in% -25:-1),
          review_stretch = as.numeric(D$eligible & D$off %in% -7:13),
          early = as.numeric(D$eligible & D$off >= -50L & D$off <= -25L),
          after = as.numeric(D$eligible & D$off >= 13L & D$off <= 38L))

# Each blend against live, and the second restarts against the first
PAIRS <- rbind(data.table(model = paste0("tau_", TAUS), ref = "live"), data.table(model = "trailing_s5_8", ref = "trailing"))
win <- rbindlist(lapply(seq_len(nrow(PAIRS)), function(i) rbindlist(lapply(names(W), function(s) rbindlist(lapply(c("joint", "bh", "scr"), function(ms) {
  r <- pair_window(W[[s]], PAIRS$model[i], PAIRS$ref[i], ms)
  data.table(model = PAIRS$model[i], reference = PAIRS$ref[i], window = s, measure = ms, screens = r$screens,
             model_value = r$a, ref_value = r$b, minus_ref = r$diff, lo = r$lo, hi = r$hi, games_worse = r$games_worse)
}))))))

# Each blend at single frames
OFFS <- c(-50L, -40L, -30L, -20L, -10L, 0L, 10L, 20L, 30L, 38L)
bt <- rbindlist(lapply(paste0("tau_", TAUS), function(m) rbindlist(lapply(OFFS, function(o) {
  r <- pair_window(as.numeric(D$eligible & D$off == o), m, "live", "joint")
  data.table(model = m, off = o, t = o / 25, screens = r$screens, model_value = r$a, ref_value = r$b, minus_ref = r$diff,
             lo = r$lo, hi = r$hi, games_worse = r$games_worse)
}))))

# Gap between the two restarts, the start noise
noise <- abs(win[model == "trailing_s5_8" & window == "main" & measure == "joint"]$minus_ref)

# One-frame prediction changes by frame kind, as in 53 (crossing = the screener's raw y changes sign).
b0 <- match(D$off, SQ$base_offs)
K <- data.table(row = seq_len(nrow(D)), id = D$id, off = D$off, elig = D$eligible,
                scr_side = sign(SQ$base[cbind(RW$X$idx, b0, 2L, match("y", SQ$feats))]))
K[scr_side == 0, scr_side := 1]

# Consecutive eligible frames, and whether the screener crossed
setorder(K, id, off)
K[, `:=`(prev_row = shift(row), ok = shift(off) == off - 1L & shift(elig) & elig, cross = scr_side != shift(scr_side)), by = id]
K <- K[ok %in% TRUE]
K[, kind := fifelse(cross, "screener crosses the middle", "other frames")]

# Each defender's part
marg <- function(Pm) list(guard = cbind(Pm[, 1] + Pm[, 2], Pm[, 3] + Pm[, 4], Pm[, 5]),
                          big = cbind(Pm[, 1] + Pm[, 4], Pm[, 2] + Pm[, 3], Pm[, 5]))
MODELS <- c("live", paste0("tau_", TAUS))

# Change between consecutive frames per model and part
jumps <- rbindlist(lapply(MODELS, function(m) {
  M <- marg(PROB[[m]])
  rbindlist(lapply(c("guard", "big"), function(who) {
    ch <- rowSums(abs(M[[who]][K$row, ] - M[[who]][K$prev_row, ])) / 2
    data.table(model = m, defender = who, kind = K$kind, change = ch)
  }))
}))

# Mean change, 95th percentile, and big jumps
jsum <- jumps[, .(frames = .N, mean_change = mean(change), p95 = quantile(change, .95), over_10_pts = mean(change > .10),
                  over_15_pts = sum(change > .15)), by = .(model, defender, kind)]
# How far from the middle the screener is on eligible frames, for scale.
spread <- data.table(within_ft = TAUS, share_of_frames = vapply(TAUS, function(t) mean(abs(SY) < t), 0))





## ═════════════════════════════════════════════════════════════════════════════
## 03 - PLAYS, VERDICT AND SAVE ------------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

# The example plays' forecasts per model
pr <- which(D$id %in% PLAYS & D$eligible)
pl <- rbindlist(lapply(MODELS, function(m) {
  Pm <- PROB[[m]]
  data.table(model = m, id = D$id[pr], off = D$off[pr], t = D$off[pr] / 25, over = Pm[pr, 1] + Pm[pr, 2],
             under = Pm[pr, 3] + Pm[pr, 4], show = Pm[pr, 1] + Pm[pr, 4], drop = Pm[pr, 2] + Pm[pr, 3], switch = Pm[pr, 5])
}))

# Each blend's scores and steadiness
setorder(pl, id, model, off)
mc <- function(m, who, k) jsum[model == m & defender == who & kind == k]$mean_change
verdict <- rbindlist(lapply(paste0("tau_", TAUS), function(m) {
  dr <- win[model == m & reference == "live" & measure == "joint" & window %in% c("main", "early", "after")]
  data.table(model = m, main = dr[window == "main"]$minus_ref, early = dr[window == "early"]$minus_ref,
             after = dr[window == "after"]$minus_ref, start_noise = noise, scores_hold = all(dr$minus_ref <= noise),
             guard_cross = mc(m, "guard", "screener crosses the middle"), guard_other = mc(m, "guard", "other frames"),
             big_cross = mc(m, "big", "screener crosses the middle"), big_other = mc(m, "big", "other frames"))
}))

# Steady when crossing frames move at most twice as much as other frames; the first steady blend is chosen
verdict[, steady := guard_cross <= 2 * guard_other & big_cross <= 2 * big_other]
chosen <- verdict[steady == TRUE][1]$model
verdict[, `:=`(chosen = model %in% chosen, can_replace = model %in% chosen & scores_hold)]

# Round
num <- c("model_value", "ref_value", "minus_ref", "lo", "hi")
win[, (num) := lapply(.SD, round, 4), .SDcols = num]
bt[, (num) := lapply(.SD, round, 4), .SDcols = num]
jsum[, (c("mean_change", "p95", "over_10_pts")) := lapply(.SD, round, 4), .SDcols = c("mean_change", "p95", "over_10_pts")]
pl[, (c("over", "under", "show", "drop", "switch")) := lapply(.SD, round, 3), .SDcols = c("over", "under", "show", "drop", "switch")]

# Save and print
fwrite(win, file.path(out_dir, "windows.csv"))
fwrite(bt, file.path(out_dir, "by_time.csv"))
fwrite(jsum, file.path(out_dir, "jumps.csv"))
fwrite(pl, file.path(out_dir, "plays.csv"))
fwrite(verdict, file.path(out_dir, "verdict.csv"))
fwrite(check, file.path(out_dir, "rerun_check.csv"))
fwrite(spread, file.path(out_dir, "screener_near_middle.csv"))
print(check)
print(spread)
print(win[measure == "joint", .(model, reference, window, model_value, minus_ref, lo, hi, games_worse)])
print(jsum[order(kind, defender, model)])
print(verdict)
cat("\nWrote", out_dir, "\n")
