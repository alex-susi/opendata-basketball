## ═════════════════════════════════════════════════════════════════════════════
# Screen coverage, step 59: 5 moments 0.2 s apart against live with 8 random starts each (owner, 2026-12-01).
#   Rscript screen_coverage/01_scripts/59_eight_starts_compare.R
#
# The spacing grid on the screen-spot model (50_spacing_compare.R --spot) found live's starts 5-8 beat its starts 1-4
# by 0.008, the size of the threshold. This settles the closest setting, sp5_m5 (0.8 s), with 8 starts on each side.
# Each screen's loss is averaged over the two start sets of a model (both unblended), then the two models are paired.
# Also starts 5-8 against starts 5-8 on their own. Windows as in 50 (main, -2 to -1 s, after +0.52 to +1.5 s) and every
# 0.4 s. Intervals resample whole games (2,000 draws).
#
# The rule, written before training (docs/project/coverage_experiments.md): 0.8 s replaces 1.6 s if the main curve is
# better with the interval below 0 and neither the -2 to -1 s nor the after window is worse by more than 0.006.
#
# Writes screen_coverage/03_outputs/experiments_spacing/spot/eight_starts.csv and eight_starts_by_time.csv.
## ═════════════════════════════════════════════════════════════════════════════

source_root <- function() {
  args <- commandArgs(FALSE)
  script <- sub("^--file=", "", grep("^--file=", args, value = TRUE))
  normalizePath(file.path(dirname(normalizePath(script)), "..", "..", ".."), winslash = "/")
}
root <- source_root()
suppressPackageStartupMessages(library(data.table))
source(file.path(root, "screen_coverage", "01_scripts", "R", "window_weights.R"))
ep_dir <- file.path(root, "screen_coverage", "02_cache", "episodes_v2")
run_dir <- file.path(root, "screen_coverage", "02_cache", "experiments", "coverage_product")
out_dir <- file.path(root, "screen_coverage", "03_outputs", "experiments_spacing", "spot")
dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)
REPS <- 2000L
NOISE <- 0.006





## ═════════════════════════════════════════════════════════════════════════════
## 01 - LOSSES -----------------------------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

PR <- readRDS(file.path(ep_dir, "predictions.rds"))
RW <- readRDS(file.path(ep_dir, "rows.rds"))
D <- copy(PR$rows)
D[, y := match(call, PR$calls)]
GAMES <- sort(unique(D$game_id))
RUNS <- c(live_1_4 = "b2_trailing_noturn_spot_s1-4", live_5_8 = "b2_trailing_noturn_spot_s5-8",
          sp5_m5_1_4 = "b2_trailing_noturn_spot_sp5_m5_s1-4", sp5_m5_5_8 = "b2_trailing_noturn_spot_sp5_m5_s5-8")
# Joint log loss of each run's held-out probabilities on the episode rows.
LOSS <- lapply(RUNS, function(r) {
  Pm <- matrix(NA_real_, nrow(D), 5)
  for (g in GAMES) {
    o <- readRDS(file.path(run_dir, r, sprintf("seqheads_%d.rds", g)))
    stopifnot(identical(o$data$episode_rules, PR$episode_rules), identical(o$screen_ids, RW$P$id))
    Pm[o$rows, ] <- o$prob
  }
  stopifnot(!anyNA(Pm))
  -log(pmax(Pm[cbind(seq_len(nrow(D)), D$y)], 1e-12))
})
LOSS$live_8 <- (LOSS$live_1_4 + LOSS$live_5_8) / 2
LOSS$sp5_m5_8 <- (LOSS$sp5_m5_1_4 + LOSS$sp5_m5_5_8) / 2





## ═════════════════════════════════════════════════════════════════════════════
## 02 - PAIRING ----------------------------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

# Each screen counts once per window (its eligible frames averaged), interval from resampling whole games.
pair <- function(w, a, b) {
  d <- data.table(id = D$id, g = D$game_id, w = w, a = LOSS[[a]], b = LOSS[[b]])[w > 0]
  s <- d[, .(g = g[1], va = sum(w * a) / sum(w), vb = sum(w * b) / sum(w)), by = id]
  s[, v := va - vb]
  set.seed(1)
  gs <- tapply(s$v, s$g, sum)
  gn <- tapply(s$v, s$g, length)
  bt <- replicate(REPS, {
    k <- sample(names(gs), length(gs), TRUE)
    sum(gs[k]) / sum(gn[k])
  })
  data.table(screens = nrow(s), a_value = mean(s$va), b_value = mean(s$vb), a_minus_b = mean(s$v),
             lo = unname(quantile(bt, .025)), hi = unname(quantile(bt, .975)), games_worse = sum(tapply(s$v, s$g, mean) > 0))
}
W <- list(main = fifelse(D$eligible, window_weight(D$off, "main"), 0),
          early = as.numeric(D$eligible & D$off >= -50L & D$off <= -25L),
          after = as.numeric(D$eligible & D$off >= 13L & D$off <= 38L))
PAIRS <- list(eight_starts = c("sp5_m5_8", "live_8"), starts_5_8 = c("sp5_m5_5_8", "live_5_8"),
              starts_1_4 = c("sp5_m5_1_4", "live_1_4"), live_5_8_vs_1_4 = c("live_5_8", "live_1_4"),
              sp5_m5_5_8_vs_1_4 = c("sp5_m5_5_8", "sp5_m5_1_4"))
win <- rbindlist(lapply(names(PAIRS), function(p) rbindlist(lapply(names(W), function(s) {
  cbind(data.table(pair = p, window = s), pair(W[[s]], PAIRS[[p]][1], PAIRS[[p]][2]))
}))))
OFFS <- c(-50L, -40L, -30L, -20L, -10L, 0L, 10L, 20L, 30L, 38L)
bt <- rbindlist(lapply(OFFS, function(o) cbind(data.table(t = o / 25), pair(as.numeric(D$eligible & D$off == o), "sp5_m5_8", "live_8"))))





## ═════════════════════════════════════════════════════════════════════════════
## 03 - VERDICT ----------------------------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

e8 <- win[pair == "eight_starts"]
better <- e8[window == "main"]$hi < 0
not_worse <- all(e8[window %in% c("early", "after")]$a_minus_b <= NOISE)
verdict <- if (better && not_worse) "0.8 s replaces 1.6 s" else if (e8[window == "main"]$lo < 0 && e8[window == "main"]$hi > 0) "0.8 s ties 1.6 s, live stays" else "1.6 s stays"
num <- c("a_value", "b_value", "a_minus_b", "lo", "hi")
win[, (num) := lapply(.SD, round, 4), .SDcols = num]
bt[, (num) := lapply(.SD, round, 4), .SDcols = num]
fwrite(win, file.path(out_dir, "eight_starts.csv"))
fwrite(bt, file.path(out_dir, "eight_starts_by_time.csv"))
print(win)
print(bt[, .(t, a_minus_b, lo, hi, games_worse)])
cat("\nVerdict:", verdict, "\n")
