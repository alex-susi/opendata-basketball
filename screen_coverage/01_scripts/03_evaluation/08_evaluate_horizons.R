## ═════════════════════════════════════════════════════════════════════════════
# Screen coverage, 03_evaluation/08: the evaluation report (coverage product plan, Phase 5, 2026-11-27).
#   Rscript screen_coverage/01_scripts/03_evaluation/08_evaluate_horizons.R
#
# Scores every forecast in 02_cache/episodes_v2/predictions.rds
#   (01_inputs/07_episode_predictions.R) under the evaluation policy frozen in docs/project/coverage_product_task.md
#   (Evaluation policy) before any score was seen:
#   03 primary and secondary scores on the eligible rows, defender and switch-or-not losses, Brier,
#        legacy scores on the old cohort, all paired against the live model and (once retrained,
#        Phase 5b) the matched baseline, with whole-game intervals.
#      Retrained runs in 02_cache/experiments/coverage_product/ are added when all ten folds exist
#   04 horizons, time-specific and common cohort
#   05 calibration of the top coverage
#   06 the clear-favorite rule chosen per game from the other nine games, and "Forecast helpful from"
#   07 the switch alert at the 10% and 20% false-alert points, against the matchups table's hand-over
#   08 per game
#
# Writes screen_coverage/03_outputs/evaluation/.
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
source(file.path(scripts, "R", "window_weights.R"))
source(file.path(scripts, "R", "episode_eligibility.R"))
ep_dir <- file.path(root, "screen_coverage", "02_cache", "episodes_v2")
out_dir <- file.path(root, "screen_coverage", "03_outputs", "evaluation")
dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)





## ═════════════════════════════════════════════════════════════════════════════
## 01 - SETTINGS AND INPUTS ----------------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

# The frozen policy's settings (2026-11-27).
HORIZONS <- c(-20L, -10L, 0L, 10L, 20L, 30L, 38L)
COMMON <- c(-20L, -10L, 0L, 10L, 20L)

# Review stretch, before-marker frames and the helpful-from deadline
REVIEW_OFFS <- -7:13
PRE_OFFS <- -25:-1
DEADLINE <- 12L

# Clear-favorite rule grid, its precision target and the card's rule
FAV_LEAD <- c(.35, .40, .45, .50, .55, .60)
FAV_GAP <- c(0, .05, .10, .15, .20)
FAV_TARGET <- .75
CARD_RULE <- c(lead = .45, gap = .10)

# Switch alert run length, false-alarm points and thresholds
ALERT_RUN <- 5L
ALERT_FA <- c(.10, .20)
THRESH <- seq(.05, .95, by = .01)

# -0.9 s mark, bootstrap draws and calibration spans
BY_09 <- -23L
REPS <- 2000L
CAL_SPANS <- list("-2 to -1 s" = c(-50L, -26L), "-1 s to marker" = c(-25L, -1L), "marker to +0.5 s" = c(0L, 12L),
                  "+0.5 to +1.5 s" = c(13L, 38L))

PR <- readRDS(file.path(ep_dir, "predictions.rds"))
RW <- readRDS(file.path(ep_dir, "rows.rds"))
POSF <- readRDS(file.path(ep_dir, "positions.rds"))
stopifnot(identical(PR$episode_rules, EPISODE_RULES), identical(PR$rows$id, RW$X$id), identical(PR$rows$off, RW$X$off))
CALLS <- PR$calls
# Retrained runs on the episode rows (02_models/02_train_transformer.R --data=episodes_v2),
#   added when all ten folds exist. matched is the matched baseline (Phase 5b, starts 1-4).
# matched_s5_8 is the same retrained with starts 5-8, the size of a change from random starts alone. b4,
#   b2 and b5 are the Phase 6 candidates (01_inputs/08_coverage_experiments.R), each one change against matched.
# b2_trailing is B2 with the trailing motion inputs (01_inputs/09_trailing_motion.R, 2026-11-28).
# B2 is live since 2026-11-28, so every model is also paired against b2.
# b2_trailing_s5_8 retrains b2_trailing with starts 5-8.
# Pairing it against matched_s5_8 compares runs on the same starts,
#   and pairing it against b2_trailing gives the trailing start noise.
RUNS <- c(matched = "matched_v2_s1-4", matched_s5_8 = "matched_v2_s5-8", b4 = "b4_s1-4", b2 = "b2_s1-4", b5 = "b5_s1-4",
          b2_trailing = "b2_trailing_s1-4", b2_trailing_s5_8 = "b2_trailing_s5-8",
          b2_trailing_nohist = "b2_trailing_nohist_s1-4")
# b2_trailing_nohist (owner, 2026-11-28) is trailing B2 reading only the prediction frame: one history step,
#   no level hold, no contact memory (02_models/02_train_transformer.R --history=none).
# Its key pairing is against b2_trailing (live).
# The spacing and length grid (owner, 2026-11-28): trailing B2 with n history moments every k frames
# (02_models/02_train_transformer.R --spacing=k --moments=n), named sp<k>_m<n>. Live is sp5_m9. Each pairs against
# b2_trailing.
GRID <- c(sp2_m21 = "b2_trailing_sp2_m21_s1-4", sp1_m41 = "b2_trailing_sp1_m41_s1-4", sp5_m5 = "b2_trailing_sp5_m5_s1-4",
          sp2_m11 = "b2_trailing_sp2_m11_s1-4", sp1_m5 = "b2_trailing_sp1_m5_s1-4", sp5_m13 = "b2_trailing_sp5_m13_s1-4")
# noaccelturn (owner, 2026-11-29) is trailing B2 without acceleration and turn
#   (02_models/02_train_transformer.R --drop=accel,turn), noturn the same without turn alone (--drop=turn).
# Both pair against b2_trailing.
RUNS <- c(RUNS, GRID, noaccelturn = "b2_trailing_noaccelturn_s1-4", noturn = "b2_trailing_noturn_s1-4")
# mirror (owner, 2026-11-29) is noturn trained on both sides of the floor and averaged over both at prediction
# (02_models/02_train_transformer.R --mirror=both), mirror_nohold the same without level hold (--drop=turn,lvl_hold).
# noturn is live since 2026-11-29, so both pair against it.
RUNS <- c(RUNS, mirror = "b2_trailing_noturn_mirror_s1-4", mirror_nohold = "b2_trailing_noturn_nohold_mirror_s1-4")
CANDIDATES <- c("b4", "b2", "b5", "b2_trailing", "b2_trailing_s5_8", "b2_trailing_nohist", names(GRID), "noaccelturn", "noturn",
                "mirror", "mirror_nohold")
run_dir <- file.path(root, "screen_coverage", "02_cache", "experiments", "coverage_product")

# Each run that exists on disk joins the models
for (nm in names(RUNS)) {
  f <- file.path(run_dir, RUNS[[nm]], sprintf("seqheads_%d.rds", sort(unique(PR$rows$game_id))))
  if (!all(file.exists(f))) next
  Pm <- matrix(NA_real_, nrow(PR$rows), 5)
  for (p in f) {
    o <- readRDS(p)
    stopifnot(identical(o$data$episode_rules, PR$episode_rules), identical(o$screen_ids, RW$P$id))
    Pm[o$rows, ] <- o$prob
  }
  stopifnot(!anyNA(Pm))
  PR$prob[[nm]] <- Pm
}

# Models, references, screens and rows
MODELS <- names(PR$prob)
REFS <- intersect(c("live", "matched", "matched_s5_8", "b2", "b2_trailing", "noturn"), MODELS)
S <- RW$P
D <- copy(PR$rows)
D[, y := match(call, CALLS)]
per_screen <- fread(file.path(root, "screen_coverage", "03_outputs", "timing_audit", "per_screen.csv"))
games <- sort(unique(D$game_id))





## ═════════════════════════════════════════════════════════════════════════════
## 02 - FRAME LOSSES -----------------------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

# Joint, each defender's part and switch-or-not, per row and model.
# Groups follow CALLS' order.
BH <- list(over = 1:2, under = 3:4, switch = 5L)
SC <- list(show = c(1L, 4L), drop = 2:3, switch = 5L)
# Log loss of one defender's part
group_ll <- function(Pm, y, groups) {
  G <- sapply(groups, function(k) rowSums(Pm[, k, drop = FALSE]))
  g <- vapply(y, function(v) which(vapply(groups, function(k) v %in% k, logical(1))), 1L)
  -log(pmax(G[cbind(seq_along(y), g)], 1e-12))
}

# Per row: full coverage, each defender's part, switch or not, Brier and top coverage right
LOSS <- lapply(PR$prob, function(Pm) {
  Y <- matrix(0, nrow(Pm), 5)
  Y[cbind(seq_len(nrow(Pm)), D$y)] <- 1
  ps <- pmin(pmax(Pm[, 5], 1e-12), 1 - 1e-12)
  data.table(joint = -log(pmax(Pm[cbind(seq_len(nrow(Pm)), D$y)], 1e-12)), bh = group_ll(Pm, D$y, BH),
             scr = group_ll(Pm, D$y, SC), switch = -(D$y == 5) * log(ps) - (D$y != 5) * log(1 - ps),
             brier = rowSums((Pm - Y)^2), top_right = max.col(Pm, ties.method = "first") == D$y)
})





## ═════════════════════════════════════════════════════════════════════════════
## 03 - SCORES -----------------------------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

# Weights per score: which rows count and how much.
# Every screen's weights sum to 1 within a score.
W <- list(
  main = fifelse(D$eligible, window_weight(D$off, "main"), 0),
  before_marker = as.numeric(D$eligible & D$off %in% PRE_OFFS),
  review_stretch = as.numeric(D$eligible & D$off %in% REVIEW_OFFS),
  legacy_main = fifelse(D$old_row, window_weight(D$off, "main"), 0),
  legacy_narrow = fifelse(D$old_row, window_weight(D$off, "narrow"), 0),
  legacy_flat = as.numeric(D$old_row))

# Weighted score per screen
screen_score <- function(loss, w) {
  d <- data.table(id = D$id, game_id = D$game_id, call = D$call, l = loss, w = w)[w > 0]
  d[, .(game_id = game_id[1], call = call[1], v = sum(w * l) / sum(w)), by = id]
}

# Every model, score and measure
SCORES <- rbindlist(lapply(MODELS, function(m) rbindlist(lapply(names(W), function(s) {
  measures <- if (startsWith(s, "legacy")) "joint" else c("joint", "bh", "scr", "switch", "brier")
  rbindlist(lapply(measures, function(k) cbind(model = m, score = s, measure = k, screen_score(LOSS[[m]][[k]], W[[s]]))))
}))))
# Paired against the live model: mean difference per screen, 95% interval from resampling whole games.
boot_diff <- function(d, g) {
  set.seed(1)
  gs <- tapply(d, g, sum)
  gn <- tapply(d, g, length)
  b <- replicate(REPS, {
    k <- sample(names(gs), length(gs), TRUE)
    sum(gs[k]) / sum(gn[k])
  })
  c(lo = unname(quantile(b, .025)), hi = unname(quantile(b, .975)), games_worse = sum(tapply(d, g, mean) > 0))
}

# Means, and each model paired against each reference
summ <- SCORES[, .(screens = .N, value = mean(v)), by = .(model, score, measure)]
pair <- rbindlist(lapply(REFS, function(ref) {
  rs <- SCORES[model == ref]
  rbindlist(lapply(setdiff(MODELS, ref), function(m) {
    SCORES[model == m][rs, on = .(score, measure, id), nomatch = NULL][, {
      b <- boot_diff(v - i.v, game_id)
      .(reference = ref, minus_reference = mean(v - i.v), lo = b[["lo"]], hi = b[["hi"]], games_worse = b[["games_worse"]])
    }, by = .(model, score, measure)]
  }))
}))

# Save, then join the gap to live onto the scores
pair[, (c("minus_reference", "lo", "hi")) := lapply(.SD, round, 4), .SDcols = c("minus_reference", "lo", "hi")]
fwrite(pair, file.path(out_dir, "paired_differences.csv"))
lv <- pair[reference == "live", .(model, score, measure, minus_live = minus_reference, lo, hi, games_worse_than_live = games_worse)]
summ <- merge(summ, lv, by = c("model", "score", "measure"), all.x = TRUE)
summ[, value := round(value, 4)]
setorder(summ, measure, score, model)
fwrite(summ, file.path(out_dir, "scores.csv"))
# Screens left out of a score for having no eligible row inside its window.
left_out <- SCORES[model == "live" & measure == "joint", .(screens = .N), by = score]
left_out[, left_out := fifelse(startsWith(score, "legacy"), sum(S$old_cohort), nrow(S)) - screens]
fwrite(left_out, file.path(out_dir, "screens_per_score.csv"))
cat("\nScores (joint log loss unless noted)\n")
print(summ[measure == "joint"])
print(pair[reference == "matched" & measure == "joint"])
print(left_out)





## ═════════════════════════════════════════════════════════════════════════════
## 04 - HORIZONS ---------------------------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

# Eligible rows, and screens with every common frame
el <- D$eligible
common_ids <- D[el & off %in% COMMON, .N, by = id][N == length(COMMON)]$id

# Log loss, top coverage right and coverage mix at each horizon
hz <- rbindlist(lapply(MODELS, function(m) rbindlist(lapply(c("time-specific", "common cohort"), function(view) {
  rbindlist(lapply(HORIZONS, function(h) {
    r <- which(el & D$off == h & (view == "time-specific" | D$id %in% common_ids))
    if (!length(r) || (view == "common cohort" && !h %in% COMMON)) return(NULL)
    mix <- table(factor(D$call[r], CALLS)) / length(r)
    data.table(model = m, view = view, t = h / FPS, screens = length(r), logloss = mean(LOSS[[m]]$joint[r]),
               top_right = mean(LOSS[[m]]$top_right[r]), share_switch = mix[["switch"]],
               share_over_show = mix[["over + show"]], share_over_drop = mix[["over + drop"]])
  }))
}))))

# Round, save and print
hz[, (c("logloss", "top_right", "share_switch", "share_over_show", "share_over_drop")) :=
     lapply(.SD, round, 3), .SDcols = c("logloss", "top_right", "share_switch", "share_over_show", "share_over_drop")]
fwrite(hz, file.path(out_dir, "horizons.csv"))
cat(sprintf("\nHorizons (common cohort %d screens)\n", length(common_ids)))
print(hz[model != "so_far"])





## ═════════════════════════════════════════════════════════════════════════════
## 05 - CALIBRATION ------------------------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

# Top-coverage bins in each span, with the calibration error
cal <- rbindlist(lapply(MODELS, function(m) rbindlist(lapply(names(CAL_SPANS), function(sp) {
  a <- CAL_SPANS[[sp]]
  r <- which(el & D$off >= a[1] & D$off <= a[2])
  Pm <- PR$prob[[m]][r, , drop = FALSE]
  top <- apply(Pm, 1, max)
  d <- data.table(bin = pmin(floor(top * 10), 9), p = top, right = LOSS[[m]]$top_right[r])
  b <- d[, .(frames = .N, stated = mean(p), right = mean(right)), by = bin][order(bin)]
  b[, `:=`(model = m, span = sp, ece = sum(frames * abs(stated - right)) / sum(frames))]
  b
}))))

# Round and save
cal[, (c("stated", "right", "ece")) := lapply(.SD, round, 3), .SDcols = c("stated", "right", "ece")]
fwrite(cal, file.path(out_dir, "calibration_bins.csv"))
# Main-curve calibration error, frames weighted by the main curve.
ece_main <- rbindlist(lapply(MODELS, function(m) {
  r <- which(W$main > 0)
  w <- W$main[r] / ave(W$main[r], D$id[r], FUN = sum)
  top <- apply(PR$prob[[m]][r, , drop = FALSE], 1, max)
  d <- data.table(bin = pmin(floor(top * 10), 9), p = top, right = LOSS[[m]]$top_right[r], w = w)
  b <- d[, .(w = sum(w), stated = sum(w * p) / sum(w), right = sum(w * right) / sum(w)), by = bin]
  data.table(model = m, ece_main = round(sum(b$w * abs(b$stated - b$right)) / sum(b$w), 4))
}))
fwrite(ece_main, file.path(out_dir, "calibration_main.csv"))

# Print
cat("\nCalibration error by span\n")
print(unique(cal[, .(model, span, ece)]))
print(ece_main)





## ═════════════════════════════════════════════════════════════════════════════
## 06 - CLEAR FAVORITE AND FORECAST HELPFUL FROM -------------------------------
## ═════════════════════════════════════════════════════════════════════════════

# Leader, its share and its lead over the second, per row and model.
lead_of <- function(Pm) {
  s <- t(apply(Pm, 1, sort, decreasing = TRUE))
  data.table(leader = max.col(Pm, ties.method = "first"), p1 = s[, 1], gap = s[, 1] - s[, 2])
}
LEAD <- lapply(PR$prob, lead_of)
rules <- CJ(lead = FAV_LEAD, gap = FAV_GAP)
wm <- W$main / ave(pmax(W$main, 0), D$id, FUN = function(v) if (sum(v) > 0) sum(v) else 1)
# Precision and coverage of each candidate rule on main-curve frames of a set of rows.
rule_stats <- function(m, r) {
  Ld <- LEAD[[m]][r]
  rbindlist(lapply(seq_len(nrow(rules)), function(k) {
    fav <- Ld$p1 >= rules$lead[k] & Ld$gap >= rules$gap[k]
    w <- wm[r]
    data.table(lead = rules$lead[k], gap = rules$gap[k], coverage = sum(w * fav) / sum(w),
               precision = if (sum(w * fav) > 0) sum(w * fav * (Ld$leader == D$y[r])) / sum(w * fav) else NA_real_)
  }))
}

# Most coverage at the precision target, or the strictest rule when none reaches it
choose_rule <- function(st) {
  ok <- st[!is.na(precision) & precision >= FAV_TARGET]
  if (nrow(ok)) return(ok[order(-coverage, -lead, -gap)][1])
  st[order(-lead, -gap)][1]
}

# Rule chosen on the other nine games, scored on the held-out one, next to the card's rule
fav_choice <- rbindlist(lapply(MODELS, function(m) rbindlist(lapply(games, function(g) {
  ch <- choose_rule(rule_stats(m, which(W$main > 0 & D$game_id != g)))
  held <- rule_stats(m, which(W$main > 0 & D$game_id == g))
  card <- held[lead == CARD_RULE[["lead"]] & abs(gap - CARD_RULE[["gap"]]) < 1e-9]
  hc <- held[lead == ch$lead & abs(gap - ch$gap) < 1e-9]
  data.table(model = m, game_id = g, lead = ch$lead, gap = ch$gap, chosen_on_others_precision = round(ch$precision, 3),
             held_out_precision = round(hc$precision, 3), held_out_coverage = round(hc$coverage, 3),
             card_rule_precision = round(card$precision, 3), card_rule_coverage = round(card$coverage, 3))
}))))

# Save and print
fwrite(fav_choice, file.path(out_dir, "clear_favorite_by_game.csv"))
cat("\nClear-favorite rule chosen per game from the other nine\n")
print(fav_choice[model != "so_far"])

# Forecast helpful from: the first eligible frame where the recorded coverage is the clear favorite and stays so on
#   every eligible frame up to the deadline (+0.48 s, or the screen's stop when earlier).
big_in_screen <- vapply(seq_len(nrow(S)), function(i) any(POSF$pos[[as.character(S$game_id[i])]][S$idx[i], , "p_big"] == 1), TRUE)
helpful <- rbindlist(lapply(MODELS, function(m) {
  fc <- fav_choice[model == m]
  rr <- fc[match(D$game_id, game_id)]
  ok_row <- LEAD[[m]]$p1 >= rr$lead & LEAD[[m]]$gap >= rr$gap - 1e-9 & LEAD[[m]]$leader == D$y
  d <- data.table(id = D$id, off = D$off, ok = ok_row)[el & D$off <= DEADLINE]
  setorder(d, id, off)
  h <- d[, {
    bad <- which(!ok)
    first <- if (!length(bad)) 1L else if (max(bad) < .N) max(bad) + 1L else NA_integer_
    .(helpful_off = if (is.na(first)) NA_integer_ else off[first])
  }, by = id]
  h <- merge(S[, .(id, idx, game_id, call)], h, by = "id", all.x = TRUE)
  h[, `:=`(model = m, big_in_screen = big_in_screen[idx])]
  h
}))

# Seconds, and the approach time from the timing audit
helpful[, helpful_t := helpful_off / FPS]
helpful <- merge(helpful, per_screen[, .(id, approach_15ft)], by = "id", all.x = TRUE)

# Share helpful, median time, and share by -0.9 s and by the marker
help_sum <- function(d) d[, .(screens = .N, with_time = sum(!is.na(helpful_t)), share = round(mean(!is.na(helpful_t)), 3),
                              median_t = round(median(helpful_t, na.rm = TRUE), 2),
                              by_minus_0.9 = round(mean(!is.na(helpful_off) & helpful_off <= BY_09), 3),
                              by_marker = round(mean(!is.na(helpful_off) & helpful_off <= 0L), 3))]

# By model and by coverage
hs <- rbind(helpful[, help_sum(.SD), by = .(model)][, call := "all"], helpful[, help_sum(.SD), by = .(model, call)])
fwrite(hs, file.path(out_dir, "helpful_from.csv"))

# Helpful before the pair came within 15 ft, with and without a big
pers <- helpful[!is.na(helpful_t), .(with_time = .N,
                                     before_15ft = sum(!is.na(approach_15ft) & helpful_t < approach_15ft),
                                     approach_unknown = sum(is.na(approach_15ft))), by = .(model, big_in_screen)]
fwrite(pers, file.path(out_dir, "helpful_from_personnel.csv"))

# Print
cat("\nForecast helpful from\n")
print(hs[model != "so_far" & call == "all"])
print(pers)





## ═════════════════════════════════════════════════════════════════════════════
## 07 - SWITCH ALERT -----------------------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

# For each screen, the trailing minimum of P(switch) over runs of ALERT_RUN consecutive eligible frames.
# The first alert at threshold u is the first frame where that minimum reaches u.
alert_frame <- function(m) {
  # Eligible rows in order, with their run's minimum switch probability
  d <- data.table(id = D$id, off = D$off, p = PR$prob[[m]][, 5])[el]
  setorder(d, id, off)
  d[, run_start := off - (ALERT_RUN - 1L)]
  d[, consec := frollapply(off, ALERT_RUN, function(v) as.numeric(v[ALERT_RUN] - v[1] == ALERT_RUN - 1L)), by = id]
  d[, mn := frollapply(p, ALERT_RUN, min), by = id]
  d[is.na(consec) | consec != 1, mn := NA_real_]
  d[!is.na(mn)]
}

# First frame at or above threshold u
first_alert <- function(a, u) {
  a[mn >= u, .(alert_off = min(off)), by = id]
}
sw <- rbindlist(lapply(MODELS, function(m) {
  a <- alert_frame(m)
  # Max trailing minimum up to the +0.5 s point, per screen, gives "alerted by +0.5 s" for any threshold.
  mx <- a[off <= DEADLINE, .(mx = max(mn)), by = id]
  mx <- merge(S[, .(id, game_id, call)], mx, by = "id", all.x = TRUE)
  mx[is.na(mx), mx := -Inf]

  # Threshold set on the other games' non-switches for each false-alarm point, then alerts in the held-out game
  rbindlist(lapply(ALERT_FA, function(fa) rbindlist(lapply(games, function(g) {
    o <- mx[game_id != g & call != "switch"]
    fa_rate <- vapply(THRESH, function(u) mean(o$mx >= u), 0)
    u <- THRESH[which(fa_rate <= fa)[1]]
    fa_ <- first_alert(a[id %in% S[game_id == g]$id], u)
    h <- merge(S[game_id == g, .(id, call)], fa_, by = "id", all.x = TRUE)
    h[, `:=`(model = m, fa_point = fa, threshold = u, game_id = g)]
    h
  }))))
}))

# Alert time next to the matchups table's hand-over
sw <- merge(sw, per_screen[, .(id, mu_h_to_sd, mu_s_to_bd)], by = "id", all.x = TRUE)
sw[, `:=`(alert_t = alert_off / FPS, mu_both = pmax(mu_h_to_sd, mu_s_to_bd))]

# Switches alerted by each time, false alarms, and medians
by_t <- function(v, s) sum(!is.na(v) & v <= s)
sw_sum <- sw[, .(switches = sum(call == "switch"), by_marker = by_t(alert_t[call == "switch"], 0),
                 by_0.5 = by_t(alert_t[call == "switch"], 0.48), by_1.5 = by_t(alert_t[call == "switch"], 1.52),
                 never = sum(call == "switch" & is.na(alert_t)), others = sum(call != "switch"),
                 false_by_0.5 = by_t(alert_t[call != "switch"], 0.48), false_by_1.5 = by_t(alert_t[call != "switch"], 1.52),
                 median_first_alert = round(median(alert_t[call == "switch"], na.rm = TRUE), 2),
                 median_alert_minus_matchups = round(median((alert_t - mu_both)[call == "switch"], na.rm = TRUE), 2),
                 thresholds = paste(range(threshold), collapse = " to ")), by = .(model, fa_point)]

# Save and print
fwrite(sw_sum, file.path(out_dir, "switch_alert.csv"))
cat("\nSwitch alert\n")
print(sw_sum)





## ═════════════════════════════════════════════════════════════════════════════
## 08 - PER GAME ---------------------------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

pg <- dcast(SCORES[measure == "joint" & score %in% c("main", "before_marker", "review_stretch"),
                   .(v = mean(v), screens = .N), by = .(model, score, game_id)],
            game_id + score ~ model, value.var = c("v", "screens"))
fwrite(pg, file.path(out_dir, "by_game.csv"))
saveRDS(list(scores = SCORES, helpful = helpful, switch = sw, fav = fav_choice, made = format(Sys.time())),
        file.path(ep_dir, "evaluation.rds"))





## ═════════════════════════════════════════════════════════════════════════════
## 09 - PHASE 6 PROMOTION CONDITIONS -------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

# The five conditions of the frozen policy, each candidate against the matched baseline, plus the random-start bar
#   (the matched baseline's starts 5-8 against 1-4 on the primary score).
cands <- intersect(CANDIDATES, MODELS)
if (length(cands) && "matched" %in% MODELS) {
  # Pairs against the matched baseline, the start noise and the alert counts
  pm <- pair[reference == "matched" & measure == "joint"]
  noise <- if ("matched_s5_8" %in% MODELS) abs(pm[model == "matched_s5_8" & score == "main"]$minus_reference) else NA_real_
  alerted <- sw_sum[fa_point == ALERT_FA[1], .(model, by_0.5)]

  # Each candidate's five conditions
  promo <- rbindlist(lapply(cands, function(m) {
    mn <- pm[model == m & score == "main"]
    data.table(model = m, main_minus_matched = mn$minus_reference, lo = mn$lo, hi = mn$hi,
               c1_interval_below_0 = mn$hi < 0, c2_better_in_6_games = (length(games) - mn$games_worse) >= 6,
               c3_secondary_not_worse = all(pm[model == m & score %in% c("before_marker", "review_stretch")]$minus_reference <= 0),
               c4_calibration_within_0.02 = ece_main[model == m]$ece_main - ece_main[model == "matched"]$ece_main <= 0.02,
               c5_switch_alerts_not_fewer = alerted[model == m]$by_0.5 >= alerted[model == "matched"]$by_0.5,
               beats_start_noise = -mn$minus_reference > noise, start_noise = noise)
  }))

  # Promote only when all hold and the gain beats the start noise
  promo[, promote := c1_interval_below_0 & c2_better_in_6_games & c3_secondary_not_worse & c4_calibration_within_0.02 &
          c5_switch_alerts_not_fewer & beats_start_noise]

  # Save and print
  fwrite(promo, file.path(out_dir, "promotion_check.csv"))
  cat("\nPhase 6 promotion conditions against the matched baseline\n")
  print(promo)
}
cat("\nWrote", out_dir, "\n")
