## ═════════════════════════════════════════════════════════════════════════════
# Screen coverage, 02_models/01: the one-moment logistic baseline (owner, 2026-12-05).
#   Rscript screen_coverage/01_scripts/02_models/01_logistic_nohist.R [--workers=3]
#
# The owner asked for a logistic regression on the same inputs as the live transformer but without history:
#   every player's measures at the prediction frame only (R/nohist_logistic.R), the two screen defenders' pair measures,
#   the screen-set flag, the context (time to act, in-game tendencies from earlier possessions only,
#   closeness) and the four screen players' position groups.
# Together with the one-moment transformer (02_models/02_train_transformer.R --history=none --tendencies=prior) it
#   splits the live model's gain into what the network adds on the same inputs and what the 0.8 s of history adds.
#
# Held out by game like the transformer.
# For each held-out game the next game in order validates and the other eight train:
#   a multinomial logistic regression with a ridge (L2) penalty (glmnet,
#   alpha = 0) is fitted along a path of 50 penalties on the eight,
#   and the penalty with the best main-curve log loss on the validation game is kept.
# The model is then refitted on all nine games with that penalty.
# Rows are the eligible episode rows (episode rules version 2), each screen weighted 1 over its rows.
# Inputs are standardised on the fitting games; an absent player's and a missing pair's inputs are 0 after scaling.
#
# Predictions are made on every episode row of the held-out game with the court as turned and as mirrored,
#   blended within 1 ft of the middle like the live model (orientation_weight in R/predictions.R).
# The mirror rule's side alone is kept too.
#
# Writes screen_coverage/02_cache/episodes_v2/logistic_nohist.rds (prob, prob_rule [rows x 5] in rows.rds order,
#   per-fold fits and scalers) and screen_coverage/03_outputs/logistic_nohist/: folds.csv, penalty_path.csv, inputs.csv.
## ═════════════════════════════════════════════════════════════════════════════

# Repository root, three folders above this script
source_root <- function() {
  args <- commandArgs(FALSE)
  script <- sub("^--file=", "", grep("^--file=", args, value = TRUE))
  normalizePath(file.path(dirname(normalizePath(script)), "..", "..", ".."), winslash = "/")
}
root <- source_root()

# Packages
suppressPackageStartupMessages({
  library(data.table)
  library(glmnet)
  library(parallel)
})

# Helpers
scripts <- file.path(root, "screen_coverage", "01_scripts")
source(file.path(scripts, "R", "past_only.R"))
source(file.path(scripts, "R", "window_weights.R"))
source(file.path(scripts, "R", "nohist_logistic.R"))
source(file.path(scripts, "R", "predictions.R"))

# Cache and output folders
cache_dir <- file.path(root, "screen_coverage", "02_cache")
ep_dir <- file.path(cache_dir, "episodes_v2")
out_dir <- file.path(root, "screen_coverage", "03_outputs", "logistic_nohist")
dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)

# Parallel workers (--workers) and the penalty path's length
hit <- grep("^--workers=", commandArgs(TRUE), value = TRUE)
WORKERS <- if (length(hit)) as.integer(sub("^--workers=", "", hit)) else 3L
N_LAMBDA <- 50L
LAMBDA_MIN_RATIO <- 1e-6





## ═════════════════════════════════════════════════════════════════════════════
## 01 - INPUTS -----------------------------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

# Episode rows, the screen-spot sequences, the earlier-possession tendencies and the hard positions
RW <- readRDS(file.path(ep_dir, "rows.rds"))
SQ <- readRDS(file.path(ep_dir, "sequences_pairs_trailing_spot.rds"))
TP <- readRDS(file.path(ep_dir, "tendencies_prior.rds"))
POSE <- readRDS(file.path(ep_dir, "positions.rds"))
X <- RW$X
CALLS <- RW$calls
stopifnot(identical(SQ$screen_ids, RW$P$id), identical(TP$screen_ids, RW$P$id), identical(POSE$screen_ids, RW$P$id),
          identical(TP$keys, X[, paste(id, off)]), identical(TP$version, SO_FAR_PRIOR_VERSION),
          identical(SQ$rules, PAST_ONLY_RULES), !is.null(SQ$spot_version))

# Player input names, the ones that flip in the mirror, and counts
FEATS <- SQ$feats
FLIP <- SQ$flip
NS <- nrow(RW$P)
games <- sort(unique(X$game_id))

# One moment per row, as stored (not mirrored), and the screener's raw y for the mirror rule and the blend.
flat <- matrix(SQ$base, nrow = NS * length(SQ$base_offs))
H1 <- seq_history(flat, NS, X$idx, X$off, 1L, SQ$base_offs, SQ$step, SQ$feats, character(0))
rm(flat)
scr_y <- SQ$base[cbind(X$idx, match(X$off, SQ$base_offs), 2L, match("y", SQ$feats))]

# Context with the earlier-possession tendencies, the real coverage and the main-curve weights
ctx <- SQ$ctx
ctx[, colnames(TP$lsf)] <- TP$lsf
y <- factor(X$call, CALLS)
w_main <- window_weight(X$off, "main")
cat(sprintf("%d rows (%d eligible), %d screens, %d games\n", nrow(X), sum(X$eligible), NS, length(games)))

#' The design for one fold: the fold's own position groups (built without the held-out game) in the switch columns.
design_for <- function(g) {
  pa <- POSE$pos_hard[[as.character(g)]]
  sw <- do.call(cbind, lapply(1:4, function(s) pa[X$idx, s, , drop = TRUE]))
  colnames(sw) <- as.vector(t(outer(c("h", "s", "bd", "sd"), POSE$cols, paste, sep = "_")))
  logistic_design(H1, FEATS, ctx, sw, FLIP)
}





## ═════════════════════════════════════════════════════════════════════════════
## 02 - ONE FOLD ---------------------------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

#' Main-curve log loss of probabilities `p` on rows `r`: each screen's frames averaged with the main curve's weights,
#'   then screens averaged.
main_curve <- function(p, r) {
  ll <- -log(pmax(p[cbind(seq_along(r), as.integer(y[r]))], 1e-12))
  d <- data.table(idx = X$idx[r], w = w_main[r], ll = ll)[w > 0]
  d[, .(s = sum(w * ll) / sum(w)), by = idx][, mean(s)]
}

# Probabilities of the five coverages at penalty s
probs <- function(fit, Z, s) {
  p <- predict(fit, newx = Z, s = s, type = "response")
  matrix(p[, CALLS, 1], nrow(Z))
}

fit_fold <- function(g) {
  t0 <- Sys.time()
  val_g <- games[(match(g, games) %% length(games)) + 1L]
  ds <- design_for(g)
  D <- logistic_mirror_rule(ds$turned, ds$flip_cols, scr_y)
  tr <- which(!X$game_id %in% c(g, val_g) & X$eligible)
  va <- which(X$game_id == val_g & X$eligible)
  # Each screen weighted 1, spread over its rows in the fit.
  wts <- function(r) 1 / tabulate(X$idx[r], NS)[X$idx[r]]
  # 1.
  # Penalty path on the eight training games, chosen on the validation game's main curve.
  sc8 <- logistic_scaler(D, tr, ds$flip_cols)
  Z8 <- logistic_scale(D, sc8, ds$absent, ds$pair_ok)
  f8 <- glmnet(Z8[tr, ], y[tr], family = "multinomial", alpha = 0, weights = wts(tr), standardize = FALSE,
               nlambda = N_LAMBDA, lambda.min.ratio = LAMBDA_MIN_RATIO, type.multinomial = "grouped")

  # Main-curve log loss at every penalty, and the best one
  vl <- vapply(f8$lambda, function(s) main_curve(probs(f8, Z8[va, ], s), va), 0)
  best <- which.min(vl)
  path <- data.table(test_game = g, val_game = val_g, step = seq_along(f8$lambda), lambda = f8$lambda, val_main = vl,
                     chosen = seq_along(f8$lambda) == best)
  # 2.
  # Refit on all nine with the chosen penalty (the path down to it, as glmnet fits paths).
  fit9 <- c(tr, which(X$game_id == val_g & X$eligible))
  sc9 <- logistic_scaler(D, fit9, ds$flip_cols)
  Z9 <- logistic_scale(D, sc9, ds$absent, ds$pair_ok)
  lam <- f8$lambda[seq_len(best)]
  f9 <- glmnet(Z9[fit9, ], y[fit9], family = "multinomial", alpha = 0, weights = wts(fit9), standardize = FALSE,
               lambda = lam, type.multinomial = "grouped")
  # 3.
  # Held-out rows, as turned and mirrored, blended within BLEND_TAU of the middle.
  te <- which(X$game_id == g)
  Zt <- logistic_scale(ds$turned[te, , drop = FALSE], sc9, ds$absent[te, , drop = FALSE], ds$pair_ok)
  Dm <- ds$turned[te, , drop = FALSE]
  Dm[, ds$flip_cols] <- -Dm[, ds$flip_cols]
  Zm <- logistic_scale(Dm, sc9, ds$absent[te, , drop = FALSE], ds$pair_ok)

  # Forecasts at the chosen penalty from both sides, blended by the screener's y
  s <- f9$lambda[length(f9$lambda)]
  pt <- probs(f9, Zt, s)
  pm <- probs(f9, Zm, s)
  wt <- orientation_weight(scr_y[te])
  list(test_game = g, val_game = val_g, rows = te, prob = pt * wt + pm * (1 - wt),
       prob_rule = ifelse(scr_y[te] >= 0, 1, 0) * pt + ifelse(scr_y[te] >= 0, 0, 1) * pm,
       lambda = s, scaler = sc9, inputs = colnames(D)[sc9$keep], flip_cols = ds$flip_cols, pair_ok = ds$pair_ok,
       coef = lapply(coef(f9, s = s), as.matrix), path = path, val_main = vl[best], fit_rows = length(fit9),
       seconds = as.numeric(Sys.time() - t0, units = "secs"))
}





## ═════════════════════════════════════════════════════════════════════════════
## 03 - ALL TEN FOLDS ----------------------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

# --only=<game>: one fold in this process, printed and not saved (a timing and sanity check).
hit <- grep("^--only=", commandArgs(TRUE), value = TRUE)
if (length(hit)) {
  f <- fit_fold(as.integer(sub("^--only=", "", hit)))
  r <- intersect(which(X$eligible), f$rows)
  cat(sprintf("Fold %d: lambda %.4g, validation main curve %.4f, test main curve %.4f, %d inputs, %.0f s\n", f$test_game,
              f$lambda, f$val_main, main_curve(f$prob[match(r, f$rows), ], r), length(f$inputs), f$seconds))
  print(f$path[, .(step, lambda = signif(lambda, 3), val_main = round(val_main, 4), chosen)])
  quit(save = "no")
}

# Fit the ten folds in parallel
cl <- makeCluster(WORKERS)
invisible(clusterEvalQ(cl, suppressPackageStartupMessages({
  library(data.table)
  library(glmnet)
})))
clusterExport(cl, c("X", "H1", "FEATS", "FLIP", "ctx", "POSE", "scr_y", "y", "w_main", "games", "NS", "CALLS", "N_LAMBDA",
                    "LAMBDA_MIN_RATIO", "design_for", "main_curve", "probs", "fit_fold", "logistic_design",
                    "logistic_mirror_rule", "logistic_scaler", "logistic_scale", "logistic_slot_of", "orientation_weight",
                    "BLEND_TAU", "LOGIT_DROP", "LOGIT_CTX", "LOGIT_SLOTS"))
FITS <- parLapply(cl, games, fit_fold)
stopCluster(cl)
names(FITS) <- games

# Put each fold's forecasts back in row order
prob <- prob_rule <- matrix(NA_real_, nrow(X), length(CALLS), dimnames = list(NULL, CALLS))
for (f in FITS) {
  prob[f$rows, ] <- f$prob
  prob_rule[f$rows, ] <- f$prob_rule
}
stopifnot(!anyNA(prob), all(abs(rowSums(prob) - 1) < 1e-8))

# Fold table with each test game's main curve
folds <- rbindlist(lapply(FITS, function(f) data.table(test_game = f$test_game, val_game = f$val_game, lambda = f$lambda,
                                                      val_main_curve = f$val_main, inputs = length(f$inputs),
                                                      fit_rows = f$fit_rows, seconds = round(f$seconds))))
el <- which(X$eligible)
folds[, test_main_curve := vapply(test_game, function(g) {
  r <- intersect(el, which(X$game_id == g))
  main_curve(prob[r, ], r)
}, 0)]

# Report
print(folds)
cat(sprintf("Pooled main curve on the eligible rows: %.4f (mirror rule side only %.4f)\n",
            main_curve(prob[el, ], el), main_curve(prob_rule[el, ], el)))

# Save the folds, penalty paths, inputs and forecasts
fwrite(folds, file.path(out_dir, "folds.csv"))
fwrite(rbindlist(lapply(FITS, `[[`, "path")), file.path(out_dir, "penalty_path.csv"))
fwrite(data.table(input = FITS[[1]]$inputs), file.path(out_dir, "inputs.csv"))
saveRDS(list(prob = prob, prob_rule = prob_rule, keys = X[, paste(id, off)], screen_ids = RW$P$id, calls = CALLS,
             fits = lapply(FITS, function(f) f[c("test_game", "val_game", "lambda", "scaler", "inputs", "flip_cols",
                                                 "pair_ok", "coef", "val_main")]),
             version = LOGIT_VERSION, tendencies = SO_FAR_PRIOR_VERSION, rules = PAST_ONLY_RULES,
             episode_rules = RW$episode_rules, spot_version = SQ$spot_version, blend_tau = BLEND_TAU,
             made = format(Sys.time(), "%Y-%m-%d %H:%M:%S")),
        file.path(ep_dir, "logistic_nohist.rds"))
cat("Wrote", file.path(ep_dir, "logistic_nohist.rds"), "\n")
