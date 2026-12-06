## ═════════════════════════════════════════════════════════════════════════════
# Screen coverage, step 50: history spacing and length on trailing B2 (owner, 2026-11-28).
#   Rscript screen_coverage/01_scripts/50_spacing_compare.R [--spot]
#
# Pairs each run of the grid (03_train_transformer.R --spacing=k --moments=n, named sp<k>_m<n>) against live trailing
# B2 (9 moments 5 frames apart, b2_trailing_s1-4) on the same eligible episode rows, as 48_history_compare.R does for
# the no-history run. Runs not yet complete are skipped. Windows:
#   main            the frozen main curve (R/window_weights.R)
#   before_marker   even weight, -1 s to the marker (secondary score)
#   review_stretch  even weight, -0.3 s to +0.54 s (secondary score)
#   early           -2 s to -1 s, before the main curve has full weight
#   after           +0.52 s to +1.5 s, after the main curve has reached zero
# and every 0.4 s from -2 s to +1.52 s. Each screen counts once per window (its eligible frames averaged). Intervals
# resample whole games (2,000 draws). Start noise: live's starts 5-8 against 1-4. The no-history run is listed as the
# zero-length end of the grid.
#
# The judging rule, set before training (docs/project/coverage_experiments.md): a setting replaces live only if it
# beats live on the main curve by more than start noise with an interval below 0, is not worse on the after window,
# and passes the five frozen conditions against matched (40_evaluate_horizons.R, promotion_check.csv).
#
# Writes screen_coverage/03_outputs/experiments_spacing/windows.csv, by_time.csv and verdict.csv.
#
# --spot (owner, 2026-11-30): the same grid rerun on the screen-spot model (live since 2026-11-30). Live is its
# unblended folds (b2_trailing_noturn_spot_s1-4), start noise its starts 5-8, and each run is
# b2_trailing_noturn_spot_sp<k>_m<n>_s1-4. Same windows and rule. Writes to experiments_spacing/spot/.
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
SPOT <- "--spot" %in% commandArgs(TRUE)
out_dir <- file.path(root, "screen_coverage", "03_outputs", "experiments_spacing")
if (SPOT) out_dir <- file.path(out_dir, "spot")
eval_dir <- file.path(root, "screen_coverage", "03_outputs", "evaluation")
dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)
REPS <- 2000L





## ═════════════════════════════════════════════════════════════════════════════
## 01 - PREDICTIONS ------------------------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

PR <- readRDS(file.path(ep_dir, "predictions.rds"))
RW <- readRDS(file.path(ep_dir, "rows.rds"))
D <- copy(PR$rows)
CALLS <- PR$calls
D[, y := match(call, CALLS)]
GAMES <- sort(unique(D$game_id))
RUNS <- c(live = "b2_trailing_s1-4", live_s5_8 = "b2_trailing_s5-8", nohist = "b2_trailing_nohist_s1-4",
          sp1_m5 = "b2_trailing_sp1_m5_s1-4", sp5_m5 = "b2_trailing_sp5_m5_s1-4", sp2_m11 = "b2_trailing_sp2_m11_s1-4",
          sp2_m21 = "b2_trailing_sp2_m21_s1-4", sp1_m41 = "b2_trailing_sp1_m41_s1-4", sp5_m13 = "b2_trailing_sp5_m13_s1-4",
          noaccelturn = "b2_trailing_noaccelturn_s1-4", noturn = "b2_trailing_noturn_s1-4")
if (SPOT) RUNS <- c(live = "b2_trailing_noturn_spot_s1-4", live_s5_8 = "b2_trailing_noturn_spot_s5-8",
                    setNames(sprintf("b2_trailing_noturn_spot_%s_s1-4", c("sp1_m5", "sp5_m5", "sp2_m11", "sp2_m21", "sp1_m41", "sp5_m13")),
                             c("sp1_m5", "sp5_m5", "sp2_m11", "sp2_m21", "sp1_m41", "sp5_m13")))
complete <- vapply(RUNS, function(r) all(file.exists(file.path(run_dir, r, sprintf("seqheads_%d.rds", GAMES)))), TRUE)
if (any(!complete)) cat("Skipped (not complete):", paste(names(RUNS)[!complete], collapse = ", "), "\n")
RUNS <- RUNS[complete]
stopifnot(all(c("live", "live_s5_8") %in% names(RUNS)))
# Each run's held-out probabilities on the episode rows, and its spacing, moments and reach.
SETTING <- list()
load_run <- function(nm) {
  Pm <- matrix(NA_real_, nrow(D), 5)
  for (g in GAMES) {
    o <- readRDS(file.path(run_dir, RUNS[[nm]], sprintf("seqheads_%d.rds", g)))
    stopifnot(identical(o$data$episode_rules, PR$episode_rules), identical(o$screen_ids, RW$P$id), identical(o$best$seed, 1:4) || nm == "live_s5_8")
    Pm[o$rows, ] <- o$prob
  }
  sp <- if (is.null(o$data$spacing)) 5L else o$data$spacing
  SETTING[[nm]] <<- data.table(model = nm, spacing_s = sp / 25, moments = o$k_steps, history_s = (o$k_steps - 1L) * sp / 25,
                               cache = if (is.null(o$data$cache)) "sequences_pairs_trailing.rds" else o$data$cache)
  stopifnot(!anyNA(Pm))
  Pm
}
PROB <- setNames(lapply(names(RUNS), load_run), names(RUNS))
SETTING <- rbindlist(SETTING)





## ═════════════════════════════════════════════════════════════════════════════
## 02 - LOSSES AND PAIRING -----------------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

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
# Paired difference per screen, interval from resampling whole games.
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





## ═════════════════════════════════════════════════════════════════════════════
## 03 - WINDOWS AND TIMES ------------------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

W <- list(main = fifelse(D$eligible, window_weight(D$off, "main"), 0),
          before_marker = as.numeric(D$eligible & D$off %in% -25:-1),
          review_stretch = as.numeric(D$eligible & D$off %in% -7:13),
          early = as.numeric(D$eligible & D$off >= -50L & D$off <= -25L),
          after = as.numeric(D$eligible & D$off >= 13L & D$off <= 38L))
MODELS <- setdiff(names(RUNS), "live")
win <- rbindlist(lapply(MODELS, function(m) rbindlist(lapply(names(W), function(s) rbindlist(lapply(c("joint", "bh", "scr"), function(ms) {
  r <- pair_window(W[[s]], m, "live", ms)
  data.table(model = m, window = s, measure = ms, screens = r$screens, model_value = r$a, live_value = r$b,
             minus_live = r$diff, lo = r$lo, hi = r$hi, games_worse = r$games_worse)
}))))))
win <- merge(SETTING, win, by = "model", all.y = TRUE)
OFFS <- c(-50L, -40L, -30L, -20L, -10L, 0L, 10L, 20L, 30L, 38L)
bt <- rbindlist(lapply(MODELS, function(m) rbindlist(lapply(OFFS, function(o) {
  r <- pair_window(as.numeric(D$eligible & D$off == o), m, "live", "joint")
  data.table(model = m, off = o, t = o / 25, screens = r$screens, model_value = r$a, live_value = r$b, minus_live = r$diff,
             lo = r$lo, hi = r$hi, games_worse = r$games_worse)
}))))





## ═════════════════════════════════════════════════════════════════════════════
## 04 - VERDICT ----------------------------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

# The rule set before training, for each grid run (not the live restart or the no-history run).
noise <- abs(win[model == "live_s5_8" & window == "main" & measure == "joint"]$minus_live)
promo <- if (SPOT) NULL else if (file.exists(file.path(eval_dir, "promotion_check.csv"))) fread(file.path(eval_dir, "promotion_check.csv")) else NULL
grid <- intersect(c("sp1_m5", "sp5_m5", "sp2_m11", "sp2_m21", "sp1_m41", "sp5_m13"), MODELS)
verdict <- rbindlist(lapply(grid, function(m) {
  mn <- win[model == m & window == "main" & measure == "joint"]
  af <- win[model == m & window == "after" & measure == "joint"]
  five <- if (is.null(promo) || !m %in% promo$model) NA else promo[model == m]$promote
  data.table(model = m, main_minus_live = mn$minus_live, main_lo = mn$lo, main_hi = mn$hi, start_noise = noise,
             beats_live = mn$hi < 0 && -mn$minus_live > noise, after_minus_live = af$minus_live, after_hi = af$hi,
             after_not_worse = af$minus_live <= 0, five_conditions_vs_matched = five)
}))
if (nrow(verdict)) verdict[, replaces_live := beats_live & after_not_worse & (SPOT | five_conditions_vs_matched %in% TRUE)]
# Trailing B2 without acceleration and turn, and without turn alone (owner, 2026-11-29), judged by their own rule set
# before training: a run matches live if the main curve, -2 s to -1 s and after-screen windows each sit under start
# noise.
drops <- intersect(c("noaccelturn", "noturn"), MODELS)
if (length(drops)) {
  drop_verdict <- rbindlist(lapply(drops, function(m) {
    dr <- win[model == m & measure == "joint" & window %in% c("main", "early", "after")]
    five <- if (is.null(promo) || !m %in% promo$model) NA else promo[model == m]$promote
    data.table(model = m, main = dr[window == "main"]$minus_live, main_lo = dr[window == "main"]$lo,
               main_hi = dr[window == "main"]$hi, early = dr[window == "early"]$minus_live,
               after = dr[window == "after"]$minus_live, start_noise = noise, matches_live = all(dr$minus_live < noise),
               better_than_live = dr[window == "main"]$hi < 0 && -dr[window == "main"]$minus_live > noise &&
                 dr[window == "after"]$minus_live <= 0,
               five_conditions_vs_matched = five)
  }))
  fwrite(drop_verdict, file.path(out_dir, "drop_verdict.csv"))
  print(drop_verdict)
}
num <- c("model_value", "live_value", "minus_live", "lo", "hi")
win[, (num) := lapply(.SD, round, 4), .SDcols = num]
bt[, (num) := lapply(.SD, round, 4), .SDcols = num]
fwrite(win, file.path(out_dir, "windows.csv"))
fwrite(bt, file.path(out_dir, "by_time.csv"))
fwrite(verdict, file.path(out_dir, "verdict.csv"))
print(win[measure == "joint", .(model, history_s, spacing_s, window, model_value, minus_live, lo, hi, games_worse)])
print(verdict)
cat("\nWrote", out_dir, "\n")
