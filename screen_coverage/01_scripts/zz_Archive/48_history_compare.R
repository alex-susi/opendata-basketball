## ═════════════════════════════════════════════════════════════════════════════
# Screen coverage, step 48: what the 1.6 s history adds to trailing B2 (owner, 2026-11-28).
#   Rscript screen_coverage/01_scripts/48_history_compare.R
#
# Pairs the no-history run (b2_trailing_nohist_s1-4: 03_train_transformer.R --history=none, one step and no level
# hold or contact memory) against live trailing B2 (b2_trailing_s1-4) on the same eligible episode rows, by time from
# the marker and over three windows:
#   main      the frozen main curve (R/window_weights.R)
#   early     −2 s to −1 s, before the main curve has full weight
#   after     +0.52 s to +1.5 s, after the main curve has reached zero
# Each screen counts once per window (its eligible frames averaged). Intervals resample whole games (2,000 draws).
# Start noise for comparison: trailing starts 5–8 against starts 1–4 on the same rows.
#
# Writes screen_coverage/03_outputs/experiments_history/by_time.csv and windows.csv.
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
out_dir <- file.path(root, "screen_coverage", "03_outputs", "experiments_history")
dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)
REPS <- 2000L





## ═════════════════════════════════════════════════════════════════════════════
## 01 - PREDICTIONS ------------------------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

# Held-out probabilities of each run on the episode rows, filled fold by fold.
PR <- readRDS(file.path(ep_dir, "predictions.rds"))
RW <- readRDS(file.path(ep_dir, "rows.rds"))
D <- copy(PR$rows)
CALLS <- PR$calls
D[, y := match(call, CALLS)]
RUNS <- c(live = "b2_trailing_s1-4", nohist = "b2_trailing_nohist_s1-4", live_s5_8 = "b2_trailing_s5-8")
load_run <- function(run) {
  Pm <- matrix(NA_real_, nrow(D), 5)
  for (g in sort(unique(D$game_id))) {
    o <- readRDS(file.path(run_dir, run, sprintf("seqheads_%d.rds", g)))
    stopifnot(identical(o$data$episode_rules, PR$episode_rules), identical(o$screen_ids, RW$P$id))
    Pm[o$rows, ] <- o$prob
  }
  stopifnot(!anyNA(Pm))
  Pm
}
PROB <- lapply(RUNS, load_run)
nh <- readRDS(file.path(run_dir, RUNS[["nohist"]], sprintf("seqheads_%d.rds", D$game_id[1])))
stopifnot(identical(nh$data$history, "none"), nh$k_steps == 1L)





## ═════════════════════════════════════════════════════════════════════════════
## 02 - LOSSES -----------------------------------------------------------------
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
          early = as.numeric(D$eligible & D$off >= -50L & D$off <= -25L),
          after = as.numeric(D$eligible & D$off >= 13L & D$off <= 38L))
PAIRS <- list(c("nohist", "live"), c("live_s5_8", "live"))
win <- rbindlist(lapply(PAIRS, function(p) rbindlist(lapply(names(W), function(s) rbindlist(lapply(c("joint", "bh", "scr"), function(m) {
  r <- pair_window(W[[s]], p[1], p[2], m)
  data.table(model = p[1], reference = p[2], window = s, measure = m, screens = r$screens, model_value = r$a,
             reference_value = r$b, minus_reference = r$diff, lo = r$lo, hi = r$hi, games_worse = r$games_worse)
}))))))
OFFS <- c(-50L, -40L, -30L, -20L, -10L, 0L, 10L, 20L, 30L, 38L)
bt <- rbindlist(lapply(OFFS, function(o) {
  r <- pair_window(as.numeric(D$eligible & D$off == o), "nohist", "live", "joint")
  data.table(off = o, t = o / 25, screens = r$screens, nohist = r$a, live = r$b, minus_live = r$diff, lo = r$lo,
             hi = r$hi, games_worse = r$games_worse)
}))
num <- c("model_value", "reference_value", "minus_reference", "lo", "hi")
win[, (num) := lapply(.SD, round, 4), .SDcols = num]
bt[, (c("nohist", "live", "minus_live", "lo", "hi")) := lapply(.SD, round, 4), .SDcols = c("nohist", "live", "minus_live", "lo", "hi")]
fwrite(win, file.path(out_dir, "windows.csv"))
fwrite(bt, file.path(out_dir, "by_time.csv"))
print(win)
print(bt)
