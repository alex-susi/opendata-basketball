## ═════════════════════════════════════════════════════════════════════════════
# Screen coverage, step 53: both sides of the floor, and no level hold (owner, 2026-11-29).
#   Rscript screen_coverage/01_scripts/53_mirror_hold_compare.R
#
# Runs against live (trailing B2 without turn, b2_trailing_noturn_s1-4), on the same eligible episode rows:
#   mirror          trained on both sides of the floor, both sides averaged at prediction (03 --mirror=both)
#   mirror_nohold   the same without the level-hold input (03 --mirror=both --drop=turn,lvl_hold)
#   raw             no mirroring at all, the court as turned for the attack (03 --mirror=none, owner, 2026-11-29)
#   lvlmem          level hold replaced by the level memory of 54_level_memory.R (03 --level-memory, owner, 2026-11-29)
#   spot            screen-set channels measured from the screen spot, 57_screen_spot_cache.R (03 --spot, owner, 2026-11-30)
# Why: the live read jumps on the frame the screener crosses the middle of the floor (every left/right input flips)
# and on the frame a defender's level hold resets to 0 (found 2026-11-29 on pick-184439-4-161 and the Example Play).
#
#   01 log loss by window (main curve, -1 s to the marker, -0.3 to +0.54 s, -2 to -1 s, +0.52 to +1.5 s) and every
#      0.4 s, paired per screen against live, intervals from resampling whole games. Start noise is trailing B2's
#      starts 5-8 against 1-4 (b2_trailing_s5-8, the nearest restart there is)
#   02 one-frame read changes on consecutive eligible frames for each defender (half the summed change in his three
#      coverage numbers), by frame kind: the screener crosses the middle, a level hold resets, every other frame. Also
#      how often each defender's top coverage changes per screen, before and after +0.5 s
#   03 the two plays that raised it, frame by frame
#
# The judging rule, set before any result was seen (docs/project/coverage_experiments.md): a run can replace live if
# its main curve, -2 to -1 s and +0.52 to +1.5 s windows are each no worse than live by more than start noise, and
# its mean read change on screener-crossing frames is at most half of live's. mirror_nohold is judged against mirror
# the same way, with hold-reset frames in place of crossing frames.
#
# Writes screen_coverage/03_outputs/experiments_mirror/: windows.csv, by_time.csv, jumps.csv, top_changes.csv,
# plays.csv, verdict.csv.
## ═════════════════════════════════════════════════════════════════════════════

source_root <- function() {
  args <- commandArgs(FALSE)
  script <- sub("^--file=", "", grep("^--file=", args, value = TRUE))
  normalizePath(file.path(dirname(normalizePath(script)), "..", "..", ".."), winslash = "/")
}
root <- source_root()
suppressPackageStartupMessages(library(data.table))
scripts <- file.path(root, "screen_coverage", "01_scripts")
source(file.path(scripts, "R", "window_weights.R"))
ep_dir <- file.path(root, "screen_coverage", "02_cache", "episodes_v2")
run_dir <- file.path(root, "screen_coverage", "02_cache", "experiments", "coverage_product")
out_dir <- file.path(root, "screen_coverage", "03_outputs", "experiments_mirror")
dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)
REPS <- 2000L
PLAYS <- c("pick-184439-4-161", "pick-188630-1-12")





## ═════════════════════════════════════════════════════════════════════════════
## 01 - PREDICTIONS AND WINDOWS ------------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

PR <- readRDS(file.path(ep_dir, "predictions.rds"))
RW <- readRDS(file.path(ep_dir, "rows.rds"))
SQ <- readRDS(file.path(ep_dir, "sequences_pairs_trailing.rds"))
D <- copy(PR$rows)
stopifnot(identical(D$id, RW$X$id), identical(D$off, RW$X$off))
CALLS <- PR$calls
D[, y := match(call, CALLS)]
GAMES <- sort(unique(D$game_id))
RUNS <- c(live = "b2_trailing_noturn_s1-4", trailing = "b2_trailing_s1-4", trailing_s5_8 = "b2_trailing_s5-8",
          mirror = "b2_trailing_noturn_mirror_s1-4", mirror_nohold = "b2_trailing_noturn_nohold_mirror_s1-4",
          raw = "b2_trailing_noturn_raw_s1-4", lvlmem = "b2_trailing_noturn_lvlmem_s1-4",
          spot = "b2_trailing_noturn_spot_s1-4")
complete <- vapply(RUNS, function(r) all(file.exists(file.path(run_dir, r, sprintf("seqheads_%d.rds", GAMES)))), TRUE)
if (any(!complete)) cat("Skipped (not complete):", paste(names(RUNS)[!complete], collapse = ", "), "\n")
RUNS <- RUNS[complete]
stopifnot(all(c("live", "trailing", "trailing_s5_8") %in% names(RUNS)))
load_run <- function(nm) {
  Pm <- matrix(NA_real_, nrow(D), 5)
  for (g in GAMES) {
    o <- readRDS(file.path(run_dir, RUNS[[nm]], sprintf("seqheads_%d.rds", g)))
    stopifnot(identical(o$data$episode_rules, PR$episode_rules), identical(o$screen_ids, RW$P$id))
    Pm[o$rows, ] <- o$prob
  }
  stopifnot(!anyNA(Pm))
  Pm
}
PROB <- setNames(lapply(names(RUNS), load_run), names(RUNS))

# Joint log loss and each defender's part, as in 40_evaluate_horizons.R.
BH <- list(over = 1:2, under = 3:4, switch = 5L)
SC <- list(show = c(1L, 4L), drop = 2:3, switch = 5L)
group_ll <- function(Pm, y, groups) {
  G <- sapply(groups, function(k) rowSums(Pm[, k, drop = FALSE]))
  g <- vapply(y, function(v) which(vapply(groups, function(k) v %in% k, logical(1))), 1L)
  -log(pmax(G[cbind(seq_along(y), g)], 1e-12))
}
LOSS <- lapply(PROB, function(Pm) {
  data.table(joint = -log(pmax(Pm[cbind(seq_len(nrow(Pm)), D$y)], 1e-12)), bh = group_ll(Pm, D$y, BH),
             scr = group_ll(Pm, D$y, SC))
})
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
pair_window <- function(w, a, b, measure) {
  d <- data.table(id = D$id, game_id = D$game_id, w = w, la = LOSS[[a]][[measure]], lb = LOSS[[b]][[measure]])[w > 0]
  s <- d[, .(game_id = game_id[1], va = sum(w * la) / sum(w), vb = sum(w * lb) / sum(w)), by = id]
  c(list(screens = nrow(s), a = mean(s$va), b = mean(s$vb)), boot_diff(s$va - s$vb, s$game_id))
}
W <- list(main = fifelse(D$eligible, window_weight(D$off, "main"), 0),
          before_marker = as.numeric(D$eligible & D$off %in% -25:-1),
          review_stretch = as.numeric(D$eligible & D$off %in% -7:13),
          early = as.numeric(D$eligible & D$off >= -50L & D$off <= -25L),
          after = as.numeric(D$eligible & D$off >= 13L & D$off <= 38L))
# Each model against its reference: the two runs against live, mirror_nohold also against mirror, start noise.
PAIRS <- rbindlist(list(data.table(model = intersect(c("mirror", "mirror_nohold", "raw", "lvlmem", "spot"), names(RUNS)), ref = "live"),
                        if (all(c("mirror", "mirror_nohold") %in% names(RUNS))) data.table(model = "mirror_nohold", ref = "mirror"),
                        data.table(model = "trailing_s5_8", ref = "trailing")))
win <- rbindlist(lapply(seq_len(nrow(PAIRS)), function(i) rbindlist(lapply(names(W), function(s) rbindlist(lapply(c("joint", "bh", "scr"), function(ms) {
  r <- pair_window(W[[s]], PAIRS$model[i], PAIRS$ref[i], ms)
  data.table(model = PAIRS$model[i], reference = PAIRS$ref[i], window = s, measure = ms, screens = r$screens,
             model_value = r$a, ref_value = r$b, minus_ref = r$diff, lo = r$lo, hi = r$hi, games_worse = r$games_worse)
}))))))
OFFS <- c(-50L, -40L, -30L, -20L, -10L, 0L, 10L, 20L, 30L, 38L)
bt <- rbindlist(lapply(seq_len(nrow(PAIRS)), function(i) rbindlist(lapply(OFFS, function(o) {
  r <- pair_window(as.numeric(D$eligible & D$off == o), PAIRS$model[i], PAIRS$ref[i], "joint")
  data.table(model = PAIRS$model[i], reference = PAIRS$ref[i], off = o, t = o / 25, screens = r$screens, model_value = r$a,
             ref_value = r$b, minus_ref = r$diff, lo = r$lo, hi = r$hi, games_worse = r$games_worse)
}))))
noise <- abs(win[model == "trailing_s5_8" & window == "main" & measure == "joint"]$minus_ref)





## ═════════════════════════════════════════════════════════════════════════════
## 02 - ONE-FRAME READ CHANGES -------------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

# Frame kinds from the cache: the screener's raw y changes sign (the mirror flips), or a screen defender's level hold
# falls from at least 0.4 s to 0. Live reads are mirrored per row, so crossing frames are where its inputs flip.
b <- match(D$off, SQ$base_offs)
fy <- match("y", SQ$feats)
fh <- match("lvl_hold", SQ$feats)
K <- data.table(row = seq_len(nrow(D)), id = D$id, off = D$off, elig = D$eligible,
                scr_side = sign(SQ$base[cbind(RW$X$idx, b, 2L, fy)]),
                bd_hold = SQ$base[cbind(RW$X$idx, b, 3L, fh)], sd_hold = SQ$base[cbind(RW$X$idx, b, 4L, fh)])
K[scr_side == 0, scr_side := 1]
setorder(K, id, off)
K[, `:=`(prev_row = shift(row), ok = shift(off) == off - 1L & shift(elig) & elig,
         cross = scr_side != shift(scr_side), reset = (shift(bd_hold) >= .4 & bd_hold == 0) | (shift(sd_hold) >= .4 & sd_hold == 0)), by = id]
K <- K[ok %in% TRUE]
K[, kind := fifelse(cross, "screener crosses the middle", fifelse(reset, "level hold resets", "other frames"))]
marg <- function(Pm) list(guard = cbind(Pm[, 1] + Pm[, 2], Pm[, 3] + Pm[, 4], Pm[, 5]),
                          big = cbind(Pm[, 1] + Pm[, 4], Pm[, 2] + Pm[, 3], Pm[, 5]))
MODELS <- setdiff(names(RUNS), c("trailing", "trailing_s5_8"))
jumps <- rbindlist(lapply(MODELS, function(m) {
  M <- marg(PROB[[m]])
  rbindlist(lapply(c("guard", "big"), function(who) {
    ch <- rowSums(abs(M[[who]][K$row, ] - M[[who]][K$prev_row, ])) / 2
    data.table(model = m, defender = who, kind = K$kind, change = ch)
  }))
}))
jsum <- jumps[, .(frames = .N, mean_change = mean(change), p95 = quantile(change, .95), over_10_pts = mean(change > .10),
                  over_15_pts = sum(change > .15)), by = .(model, defender, kind)]
# How often each defender's top coverage changes per screen, before and after +0.5 s (eligible frames only).
top <- rbindlist(lapply(MODELS, function(m) {
  M <- marg(PROB[[m]])
  rbindlist(lapply(c("guard", "big"), function(who) {
    tk <- max.col(M[[who]], ties.method = "first")
    data.table(model = m, defender = who, id = K$id, part = fifelse(K$off <= 12L, "to +0.48 s", "+0.52 to +1.5 s"),
               changed = tk[K$row] != tk[K$prev_row])
  }))
}))
tsum <- top[, .(changes = sum(changed)), by = .(model, defender, id, part)][
  , .(screens = .N, changes_per_screen = mean(changes), screens_with_2_plus = mean(changes >= 2)), by = .(model, defender, part)]





## ═════════════════════════════════════════════════════════════════════════════
## 03 - THE TWO PLAYS AND THE VERDICT ------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

pl <- rbindlist(lapply(MODELS, function(m) {
  Pm <- PROB[[m]]
  r <- which(D$id %in% PLAYS & D$eligible)
  data.table(model = m, id = D$id[r], off = D$off[r], t = D$off[r] / 25, over = Pm[r, 1] + Pm[r, 2], under = Pm[r, 3] + Pm[r, 4],
             show = Pm[r, 1] + Pm[r, 4], drop = Pm[r, 2] + Pm[r, 3], switch = Pm[r, 5])
}))
setorder(pl, id, model, off)
mean_change <- function(m, who, k) jsum[model == m & defender == who & kind == k]$mean_change
judge <- function(m, ref, k) {
  dr <- win[model == m & reference == ref & measure == "joint" & window %in% c("main", "early", "after")]
  data.table(model = m, reference = ref, main = dr[window == "main"]$minus_ref, early = dr[window == "early"]$minus_ref,
             after = dr[window == "after"]$minus_ref, start_noise = noise, scores_hold = all(dr$minus_ref <= noise),
             frame_kind = k,
             guard_change = mean_change(m, "guard", k), guard_change_ref = mean_change(ref, "guard", k),
             big_change = mean_change(m, "big", k), big_change_ref = mean_change(ref, "big", k))
}
verdict <- rbindlist(list(if ("mirror" %in% MODELS) judge("mirror", "live", "screener crosses the middle"),
                          if ("mirror_nohold" %in% MODELS) judge("mirror_nohold", "live", "screener crosses the middle"),
                          if (all(c("mirror", "mirror_nohold") %in% MODELS)) judge("mirror_nohold", "mirror", "level hold resets"),
                          if ("raw" %in% MODELS) judge("raw", "live", "screener crosses the middle"),
                          if ("lvlmem" %in% MODELS) judge("lvlmem", "live", "level hold resets"),
                          if ("spot" %in% MODELS) judge("spot", "live", "level hold resets")))
if (nrow(verdict)) verdict[, steadier := guard_change <= guard_change_ref / 2 & big_change <= big_change_ref / 2][
  , can_replace := scores_hold & steadier]
num <- c("model_value", "ref_value", "minus_ref", "lo", "hi")
win[, (num) := lapply(.SD, round, 4), .SDcols = num]
bt[, (num) := lapply(.SD, round, 4), .SDcols = num]
jsum[, (c("mean_change", "p95", "over_10_pts")) := lapply(.SD, round, 4), .SDcols = c("mean_change", "p95", "over_10_pts")]
tsum[, (c("changes_per_screen", "screens_with_2_plus")) := lapply(.SD, round, 3), .SDcols = c("changes_per_screen", "screens_with_2_plus")]
pl[, (c("over", "under", "show", "drop", "switch")) := lapply(.SD, round, 3), .SDcols = c("over", "under", "show", "drop", "switch")]
fwrite(win, file.path(out_dir, "windows.csv"))
fwrite(bt, file.path(out_dir, "by_time.csv"))
fwrite(jsum, file.path(out_dir, "jumps.csv"))
fwrite(tsum, file.path(out_dir, "top_changes.csv"))
fwrite(pl, file.path(out_dir, "plays.csv"))
fwrite(verdict, file.path(out_dir, "verdict.csv"))
print(win[measure == "joint", .(model, reference, window, model_value, minus_ref, lo, hi, games_worse)])
print(bt[, .(model, reference, t, minus_ref, lo, hi)])
print(jsum[order(kind, defender, model)])
print(tsum[order(part, defender, model)])
print(verdict)
cat("\nWrote", out_dir, "\n")
