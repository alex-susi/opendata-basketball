## ═════════════════════════════════════════════════════════════════════════════
# Screen coverage, step 60: does the 0.8 s history move more on the pick frame? (owner, 2026-12-01)
#   Rscript screen_coverage/01_scripts/60_pick_frame_move.R
#
# The 0.8 s history (5 moments 0.2 s apart, sp5_m5) beat live with 8 starts each, most at the pick frame, the frame the
# screen-set flag turns on. A shorter history may react harder to the flag, a bigger one-frame move rather than a
# better read. For live and sp5_m5, each with starts 1-4 and 5-8 (unblended), this measures:
#   move        each defender's prediction change from the frame before the pick frame to the pick frame, half the
#               summed absolute change of his three probabilities (guard over / under / switch, big show / drop /
#               switch), as in 53_mirror_hold_compare.R. In points (x 100)
#   nearby      the same change on every other consecutive pair of eligible frames from -0.4 s to +0.48 s
#   toward      the change in the recorded coverage's probability across the pick frame, and the joint log loss on the
#               frame before and on the pick frame
# Only screens eligible on both frames. The paired difference (sp5_m5 minus live, each averaged over its two start
# sets) resamples whole games (2,000 draws).
#
# Writes screen_coverage/03_outputs/experiments_spacing/spot/pick_frame_move.csv and pick_frame_move_paired.csv.
## ═════════════════════════════════════════════════════════════════════════════

source_root <- function() {
  args <- commandArgs(FALSE)
  script <- sub("^--file=", "", grep("^--file=", args, value = TRUE))
  normalizePath(file.path(dirname(normalizePath(script)), "..", "..", ".."), winslash = "/")
}
root <- source_root()
suppressPackageStartupMessages(library(data.table))
ep_dir <- file.path(root, "screen_coverage", "02_cache", "episodes_v2")
run_dir <- file.path(root, "screen_coverage", "02_cache", "experiments", "coverage_product")
out_dir <- file.path(root, "screen_coverage", "03_outputs", "experiments_spacing", "spot")
REPS <- 2000L





## ═════════════════════════════════════════════════════════════════════════════
## 01 - PREDICTIONS ------------------------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

PR <- readRDS(file.path(ep_dir, "predictions.rds"))
RW <- readRDS(file.path(ep_dir, "rows.rds"))
D <- copy(PR$rows)
D[, `:=`(row = .I, y = match(call, PR$calls))]
GAMES <- sort(unique(D$game_id))
RUNS <- c(live_1_4 = "b2_trailing_noturn_spot_s1-4", live_5_8 = "b2_trailing_noturn_spot_s5-8",
          sp5_m5_1_4 = "b2_trailing_noturn_spot_sp5_m5_s1-4", sp5_m5_5_8 = "b2_trailing_noturn_spot_sp5_m5_s5-8")
PROB <- lapply(RUNS, function(r) {
  Pm <- matrix(NA_real_, nrow(D), 5)
  for (g in GAMES) {
    o <- readRDS(file.path(run_dir, r, sprintf("seqheads_%d.rds", g)))
    stopifnot(identical(o$data$episode_rules, PR$episode_rules), identical(o$screen_ids, RW$P$id))
    Pm[o$rows, ] <- o$prob
  }
  stopifnot(!anyNA(Pm))
  Pm
})
# Each defender's three probabilities. Coverage order: over+show, over+drop, under+drop, under+show, switch.
marg <- function(Pm) list(guard = cbind(Pm[, 1] + Pm[, 2], Pm[, 3] + Pm[, 4], Pm[, 5]),
                          big = cbind(Pm[, 1] + Pm[, 4], Pm[, 2] + Pm[, 3], Pm[, 5]))
GROUP <- list(guard = c(1L, 1L, 2L, 2L, 3L), big = c(1L, 2L, 2L, 1L, 3L))





## ═════════════════════════════════════════════════════════════════════════════
## 02 - FRAME PAIRS ------------------------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

# Consecutive eligible frames of the same screen, from -0.4 s to +0.48 s.
setorder(D, id, off)
D[, `:=`(prev_row = shift(row), ok = shift(off) == off - 1L & shift(eligible) & eligible), by = id]
K <- D[ok %in% TRUE & off >= -9L & off <= 12L, .(id, game_id, off, row, prev_row, y)]
K[, kind := fifelse(off == 0L, "pick frame", "nearby frames")]
setorder(D, row)
change <- function(Pm, who) {
  M <- marg(Pm)[[who]]
  rowSums(abs(M[K$row, ] - M[K$prev_row, ])) / 2
}
toward <- function(Pm, who) {
  M <- marg(Pm)[[who]]
  g <- GROUP[[who]][K$y]
  M[cbind(K$row, g)] - M[cbind(K$prev_row, g)]
}
CH <- rbindlist(lapply(names(RUNS), function(m) rbindlist(lapply(c("guard", "big"), function(who) {
  data.table(model = m, defender = who, id = K$id, game_id = K$game_id, kind = K$kind, change = change(PROB[[m]], who),
             toward = toward(PROB[[m]], who),
             ll_before = -log(pmax(PROB[[m]][cbind(K$prev_row, K$y)], 1e-12)), ll_now = -log(pmax(PROB[[m]][cbind(K$row, K$y)], 1e-12)))
}))))
summ <- CH[, .(frames = .N, median_move_pts = 100 * median(change), mean_move_pts = 100 * mean(change),
               p90_move_pts = 100 * quantile(change, .9), moves_over_15_pts = sum(change > .15),
               toward_recorded_pts = 100 * mean(toward), ll_before = mean(ll_before), ll_now = mean(ll_now)),
           by = .(model, defender, kind)]





## ═════════════════════════════════════════════════════════════════════════════
## 03 - PAIRED DIFFERENCE ------------------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

# Per screen, each model's pick-frame move averaged over its two start sets, then sp5_m5 minus live.
boot <- function(d, g) {
  set.seed(1)
  gs <- tapply(d, g, sum)
  gn <- tapply(d, g, length)
  b <- replicate(REPS, {
    k <- sample(names(gs), length(gs), TRUE)
    sum(gs[k]) / sum(gn[k])
  })
  list(diff = mean(d), lo = unname(quantile(b, .025)), hi = unname(quantile(b, .975)))
}
CH[, family := sub("_[0-9]_[0-9]$", "", model)]
avg <- CH[, .(change = mean(change), toward = mean(toward), ll_before = mean(ll_before), ll_now = mean(ll_now)),
          by = .(family, defender, kind, id, game_id)]
wide <- dcast(avg, defender + kind + id + game_id ~ family, value.var = c("change", "toward", "ll_before", "ll_now"))
paired <- rbindlist(lapply(c("change", "toward", "ll_before", "ll_now"), function(v) wide[, {
  r <- boot(get(paste0(v, "_sp5_m5")) - get(paste0(v, "_live")), game_id)
  .(measure = v, screens = .N, sp5_m5 = mean(get(paste0(v, "_sp5_m5"))), live = mean(get(paste0(v, "_live"))),
    sp5_m5_minus_live = r$diff, lo = r$lo, hi = r$hi)
}, by = .(defender, kind)]))
pts <- paired$measure %in% c("change", "toward")
paired[pts, (c("sp5_m5", "live", "sp5_m5_minus_live", "lo", "hi")) := lapply(.SD, function(x) 100 * x),
       .SDcols = c("sp5_m5", "live", "sp5_m5_minus_live", "lo", "hi")]
num1 <- c("median_move_pts", "mean_move_pts", "p90_move_pts", "toward_recorded_pts", "ll_before", "ll_now")
summ[, (num1) := lapply(.SD, round, 3), .SDcols = num1]
num2 <- c("sp5_m5", "live", "sp5_m5_minus_live", "lo", "hi")
paired[, (num2) := lapply(.SD, round, 3), .SDcols = num2]
fwrite(summ, file.path(out_dir, "pick_frame_move.csv"))
fwrite(paired, file.path(out_dir, "pick_frame_move_paired.csv"))
print(summ[order(kind, defender, model)])
print(paired[order(measure, kind, defender)])
cat("\nWrote", out_dir, "\n")
