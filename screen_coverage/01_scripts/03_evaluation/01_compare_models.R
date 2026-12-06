## ═════════════════════════════════════════════════════════════════════════════
# Screen coverage, 03_evaluation/01: the live model against the one-moment models and the simple baselines (owner,
#   2026-12-05).
#   Rscript screen_coverage/01_scripts/03_evaluation/01_compare_models.R
#
# The owner asked for two one-moment models beside the live transformer,
#   so the page can show how much of the gain comes from the network and how much from history:
#   live transformer      0.8 s of history (5 moments 0.2 s apart), in-game tendencies from earlier possessions only
#                           (02_cache/tf, 02_models/05_promote_prior.R)
#   one-moment transformer the same network and inputs at the prediction frame only (02_models/02_train_transformer.R
#                         --history=none, blended by 02_models/04_blend_run.R)
#   one-moment logistic   the same inputs at the prediction frame, one row of numbers per prediction, ridge multinomial
#                           (02_models/01_logistic_nohist.R)
# plus the previous live model (tendencies counting every earlier screen of the game),
#   the 26-input logistic baseline it replaces, the league mix of the other games,
#   the in-game tendencies alone and the even split.
#
# All on the 1,463 graded screens, every game predicted by models trained without it.
# Scores: the main curve (joint coverage, ball handler's defender, screener's defender), every frame weighted evenly,
#   and before (-2.0 to -0.04 s) and after (0 to +1.0 s) the screen with every frame weighted evenly.
# Each screen's frames are averaged first, then screens.
# 95% intervals resample whole games (2,000 draws, the same draws for every model and comparison).
#
# Writes screen_coverage/03_outputs/model_comparison/: scores.csv, paired_gains.csv, accuracy_by_frame.csv,
#   defender_accuracy.csv.
## ═════════════════════════════════════════════════════════════════════════════

# Repository root, three folders above this script
source_root <- function() {
  args <- commandArgs(FALSE)
  script <- sub("^--file=", "", grep("^--file=", args, value = TRUE))
  normalizePath(file.path(dirname(normalizePath(script)), "..", "..", ".."), winslash = "/")
}
root <- source_root()

# Packages, helpers and the output folder
suppressPackageStartupMessages(library(data.table))
source(file.path(root, "screen_coverage", "01_scripts", "R", "predictions.R"))
source(file.path(root, "screen_coverage", "01_scripts", "R", "window_weights.R"))
out_dir <- file.path(root, "screen_coverage", "03_outputs", "model_comparison")
dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)

# Bootstrap draws and seed
N_BOOT <- 2000L
SEED <- 20261205L





## ═════════════════════════════════════════════════════════════════════════════
## 01 - PREDICTIONS ------------------------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

# Graded rows, and a check that the live folder holds the earlier-possession model
L <- load_logistic(root)
X <- L$X
CALLS <- L$calls
dir_of <- function(parts) do.call(file.path, c(list(root), parts))
live_tf <- file.path(root, "screen_coverage", "02_cache", "tf")
o <- readRDS(file.path(live_tf, sprintf("seqheads_%d.rds", X$game_id[1])))
if (is.null(o$tendencies)) stop("02_cache/tf still holds the model with game-long tendencies: run 02_models/05_promote_prior.R first")

# League mix: the other games' coverage shares on every row
mix <- matrix(NA_real_, nrow(X), length(CALLS))
for (g in unique(X$game_id)) {
  share <- as.numeric(table(factor(L$P[game_id != g]$call, levels = CALLS))) / L$P[game_id != g, .N]
  r <- which(X$game_id == g)
  mix[r, ] <- matrix(share, length(r), length(CALLS), byrow = TRUE)
}

# Every model's forecasts on the graded rows
MODELS <- list(live = load_seqheads(root)$prob,
               nohist_transformer = load_seqheads(root, dir_of(SEQ_NOHIST_DIR))$prob,
               nohist_logistic = load_baseline(root, L),
               previous_live = load_seqheads(root, dir_of(SEQ_SHORT_DIR))$prob,
               logistic_26_inputs = L$prob[["no timing, + closeness"]],
               league_mix = mix,
               tendencies_alone = load_tendencies(root, L),
               even_split = matrix(0.2, nrow(X), length(CALLS)))
stopifnot(all(vapply(MODELS, function(P) !anyNA(P) && nrow(P) == nrow(X), TRUE)))

# Display names
LABELS <- c(live = "Live transformer", 
            nohist_transformer = "One-moment transformer", 
            nohist_logistic = "One-moment logistic",
            previous_live = "Previous live transformer (game-long tendencies)", 
            logistic_26_inputs = "26-input logistic (until 2026-12-05)",
            league_mix = "League mix of the other games", 
            tendencies_alone = "In-game tendencies alone", 
            even_split = "Even split")





## ═════════════════════════════════════════════════════════════════════════════
## 02 - PER-SCREEN SCORES ------------------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

# Main curve and every frame weighted evenly from screen_scores(); before and after the screen as flat means.
y <- match(X$call, CALLS)
per_screen <- rbindlist(lapply(names(MODELS), function(m) {
  # Each model's per-frame losses, then per-screen scores
  loss <- frame_losses(MODELS[[m]], X$call, CALLS)
  main <- screen_scores(X, loss, "main")
  flat <- screen_scores(X, loss, "flat")
  d <- data.table(idx = X$idx, before = X$off < 0, joint = loss$joint)
  win <- d[, .(before = mean(joint[before]), after = mean(joint[!before])), by = idx]
  out <- main[, .(idx, game_id, main = joint, main_guard = guard, main_big = big)]
  out[flat, on = "idx", every_frame := i.joint]
  out[win, on = "idx", `:=`(before = i.before, after = i.after)]
  out[, model := m]
}))

# One long table of screen scores
stopifnot(per_screen[, .N, by = model][, all(N == nrow(L$P))], !anyNA(per_screen))
SCORES <- c("main", "main_guard", "main_big", "every_frame", "before", "after")
long <- melt(per_screen, id.vars = c("model", "idx", "game_id"), 
             measure.vars = SCORES, variable.name = "score", value.name = "loss")

# Game bootstrap: the same draws for every model and comparison
set.seed(SEED)
games <- sort(unique(X$game_id))
draws <- replicate(N_BOOT, sample(games, replace = TRUE), simplify = FALSE)
boot_ci <- function(sum, n, game) {
  s <- setNames(sum, game)
  k <- setNames(n, game)
  v <- vapply(draws, function(g) sum(s[as.character(g)]) / sum(k[as.character(g)]), 0)
  as.list(quantile(v, c(0.025, 0.975), names = FALSE))
}

# Mean and interval of each model and score
by_game <- long[, .(sum = sum(loss), n = .N), by = .(model, score, game_id)]
scores <- by_game[, c(.(mean = sum(sum) / sum(n)), setNames(boot_ci(sum, n, game_id), c("lo", "hi"))), by = .(model, score)]
scores[, label := LABELS[model]]
fwrite(scores[, .(model, label, score, mean = round(mean, 4), lo = round(lo, 4), hi = round(hi, 4))], 
       file.path(out_dir, "scores.csv"))
print(dcast(scores, label ~ score, value.var = "mean")[order(main)], digits = 4)





## ═════════════════════════════════════════════════════════════════════════════
## 03 - PAIRED GAINS -----------------------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

# Positive = the first model is better.
# The three steps add up: one-moment transformer over the logistic (the network), live over the one-moment transformer
#   (history), and live over the logistic (both).
PAIRS <- list(c("live", "nohist_logistic", "live over one-moment logistic (network and history)"),
              c("nohist_transformer", "nohist_logistic", "one-moment transformer over one-moment logistic (network)"),
              c("live", "nohist_transformer", "live over one-moment transformer (history)"),
              c("live", "previous_live", "live over previous live (tendencies from earlier possessions)"),
              c("nohist_logistic", "logistic_26_inputs", "one-moment logistic over the 26-input logistic"))

# Per-screen differences, summed by game, then bootstrapped
wide <- dcast(long, idx + game_id + score ~ model, value.var = "loss")
gains <- rbindlist(lapply(PAIRS, function(pp) {
  d <- wide[, .(score, game_id, d = get(pp[2]) - get(pp[1]))]
  g <- d[, .(sum = sum(d), n = .N), by = .(score, game_id)]
  g[, c(.(comparison = pp[3], gain = sum(sum) / sum(n), games_better = sum(sum > 0)),
        setNames(boot_ci(sum, n, game_id), c("lo", "hi"))), by = score]
}))

# Save and print
fwrite(gains[, .(comparison, score, gain = round(gain, 4), lo = round(lo, 4), hi = round(hi, 4), games_better)],
       file.path(out_dir, "paired_gains.csv"))
print(gains[, .(comparison, score, gain = round(gain, 4), lo = round(lo, 4), hi = round(hi, 4), games_better)])





## ═════════════════════════════════════════════════════════════════════════════
## 04 - TOP COVERAGE AND EACH DEFENDER -----------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

# Each coverage's ball-defender and big parts
BD_OF <- c("over", "over", "under", "under", "switch")
BIG_OF <- c("show", "drop", "drop", "show", "switch")

# Top coverage of one defender's part
part_call <- function(Pm, of) {
  lv <- unique(of)
  lv[max.col(sapply(lv, function(l) rowSums(Pm[, of == l, drop = FALSE])), ties.method = "first")]
}

# Models scored on accuracy, plus always over + show
ACC <- c(MODELS[c("live", "nohist_transformer", "nohist_logistic", "previous_live", "tendencies_alone")],
         list(always_over_show = matrix(rep(c(1, 0, 0, 0, 0), each = nrow(X)), nrow(X))))

# Top coverage at every frame, and accuracy by frame
top <- lapply(ACC, function(Pm) max.col(Pm, ties.method = "first"))
acc <- rbindlist(lapply(names(ACC), function(m) X[, .(model = m, accuracy = mean(top[[m]][.I] == y[.I])), by = off]))
acc[, t := off / WINDOW_FPS]
fwrite(acc[, .(model, off, t, accuracy = round(accuracy, 4))], file.path(out_dir, "accuracy_by_frame.csv"))
print(dcast(acc[off %in% seq(-25, 10, 5)], model ~ t, value.var = "accuracy"), digits = 3)

# Before the pick frame: accuracy of the full coverage and of each defender's part
pre <- X$off < 0
dacc <- rbindlist(lapply(names(ACC), function(m) data.table(
  model = m, top_coverage = mean(top[[m]][pre] == y[pre]),
  ball_handler_defender = mean(part_call(ACC[[m]][pre, ], BD_OF) == BD_OF[y[pre]]),
  screener_defender = mean(part_call(ACC[[m]][pre, ], BIG_OF) == BIG_OF[y[pre]]))))

# Always over, for the ball defender
dacc <- rbind(dacc, data.table(model = "always_over", top_coverage = NA_real_,
                               ball_handler_defender = mean(BD_OF[y[pre]] == "over"), screener_defender = NA_real_))

# Save and print
fwrite(dacc[, lapply(.SD, function(v) if (is.numeric(v)) round(v, 4) else v)], file.path(out_dir, "defender_accuracy.csv"))
print(dacc, digits = 3)
cat("Wrote", out_dir, "\n")
