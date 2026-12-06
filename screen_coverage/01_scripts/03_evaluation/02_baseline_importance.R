## ═════════════════════════════════════════════════════════════════════════════
# Screen coverage, 03_evaluation/02: which inputs the one-moment logistic baseline relies on (owner, 2026-12-05).
#   Rscript screen_coverage/01_scripts/03_evaluation/02_baseline_importance.R [--repeats=5]
#
# Needs 02_models/01_logistic_nohist.R.
# Replaces zz_Archive/12_baseline_importance.R, which read the 26-input logistic.
# Two views:
#   1. Permutation, held out by game: each game's saved fold fit predicts its graded rows (the 1,463 screens,
#        -2 s to +1 s) as is and with one input group shuffled across the game's rows,
#        both court orientations blended as in
#      63. The rise in held-out log loss is how much the fit relies on that group.
#          Groups follow the players and the
#      kinds of measure (level, level changing, position, speed),
#        with the three off-ball attackers and the three off-ball defenders each one group,
#        each screen defender's pair measures one group, and every screen number its own group.
#      Repeated --repeats times and averaged.
#      Mean over the 10 games with a 95% interval from resampling games, for the five coverages before the pick frame,
#        each defender's coverage at -0.4 s and from the pick frame to +1 s.
#   2. Coefficients of one fit on all ten games (inputs standardised on all ten, the median penalty of the ten folds):
#        the change in the log-odds of each coverage against over + show for one standard deviation more of the input.
#
# Writes screen_coverage/03_outputs/logistic_nohist/importance/: permutation_importance.csv, coefficients.csv.
## ═════════════════════════════════════════════════════════════════════════════

# Repository root, three folders above this script
source_root <- function() {
  args <- commandArgs(FALSE)
  script <- sub("^--file=", "", grep("^--file=", args, value = TRUE))
  normalizePath(file.path(dirname(normalizePath(script)), "..", "..", ".."), winslash = "/")
}
root <- source_root()

# Packages and helpers
suppressPackageStartupMessages({
  library(data.table)
  library(glmnet)
})
scripts <- file.path(root, "screen_coverage", "01_scripts")
source(file.path(scripts, "R", "past_only.R"))
source(file.path(scripts, "R", "window_weights.R"))
source(file.path(scripts, "R", "nohist_logistic.R"))
source(file.path(scripts, "R", "predictions.R"))

# Folders, repeats (--repeats), seed and bootstrap draws
cache_dir <- file.path(root, "screen_coverage", "02_cache")
ep_dir <- file.path(cache_dir, "episodes_v2")
out_dir <- file.path(root, "screen_coverage", "03_outputs", "logistic_nohist", "importance")
dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)
hit <- grep("^--repeats=", commandArgs(TRUE), value = TRUE)
REPEATS <- if (length(hit)) as.integer(sub("^--repeats=", "", hit)) else 5L
SEED <- 20261205L
N_BOOT <- 2000L





## ═════════════════════════════════════════════════════════════════════════════
## 01 - INPUTS (AS 63_LOGISTIC_NOHIST.R) ---------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

# Episode caches and the one-moment logistic
RW <- readRDS(file.path(ep_dir, "rows.rds"))
SQ <- readRDS(file.path(ep_dir, "sequences_pairs_trailing_spot.rds"))
TP <- readRDS(file.path(ep_dir, "tendencies_prior.rds"))
POSE <- readRDS(file.path(ep_dir, "positions.rds"))
BL <- readRDS(file.path(ep_dir, "logistic_nohist.rds"))

# Graded rows and coverages
L <- load_logistic(root)
X <- RW$X
CALLS <- RW$calls
stopifnot(identical(TP$keys, X[, paste(id, off)]), identical(BL$keys, TP$keys), identical(BL$version, LOGIT_VERSION))

# One moment per row and the screener's raw y
NS <- nrow(RW$P)
games <- sort(unique(X$game_id))
flat <- matrix(SQ$base, nrow = NS * length(SQ$base_offs))
H1 <- seq_history(flat, NS, X$idx, X$off, 1L, SQ$base_offs, SQ$step, SQ$feats, character(0))
rm(flat)
scr_y <- SQ$base[cbind(X$idx, match(X$off, SQ$base_offs), 2L, match("y", SQ$feats))]

# Context with the earlier-possession tendencies
ctx <- SQ$ctx
ctx[, colnames(TP$lsf)] <- TP$lsf

# The design with one fold's position groups
design_for <- function(g) {
  pa <- POSE$pos_hard[[as.character(g)]]
  sw <- do.call(cbind, lapply(1:4, function(s) pa[X$idx, s, , drop = TRUE]))
  colnames(sw) <- as.vector(t(outer(c("h", "s", "bd", "sd"), POSE$cols, paste, sep = "_")))
  logistic_design(H1, SQ$feats, ctx, sw, SQ$flip)
}

# Graded rows in the episode table, labels, and each coverage's defender parts
graded <- match(L$X[, paste(id, off)], TP$keys)
stopifnot(!anyNA(graded))
y <- match(X$call, CALLS)
BD_OF <- c("over", "over", "under", "under", "switch")
BIG_OF <- c("show", "drop", "drop", "show", "switch")

# Input groups by player and kind of measure.
# Column names are <slot>.<measure> (R/nohist_logistic.R).
FAMILY <- list(level = c("lvl", "lvl_s", "lvl_h"), `level changing` = c("lvl_v", "lvl_v_s"),
               position = c("x", "y", "rel_x", "rel_y", "rel_h_x", "rel_h_y", "hoop_dist", "rel_sx", "rel_sy", "present"),
               speed = c("vx", "vy", "speed", "accel"))

# Display names of the players
WHO <- c(h = "Handler's", s = "Screener's", bd = "Ball defender's", sd = "Big's")
group_cols <- function(cn) {
  # Split each column into its player slot and measure
  slot <- sub("[.].*$", "", cn)
  meas <- sub("^[^.]*[.]", "", cn)
  g <- list()
  for (w in names(WHO)) for (f in names(FAMILY)) g[[paste(WHO[[w]], f)]] <- cn[slot == w & meas %in% FAMILY[[f]]]
  g[["Other three attackers (all measures)"]] <- cn[slot %in% c("o1", "o2", "o3")]
  g[["Other three defenders (all measures)"]] <- cn[slot %in% c("d1", "d2", "d3")]
  g[["Ball defender's gaps to handler, screener and screen spot"]] <- cn[slot == "bd" & grepl("^to_", meas)]
  g[["Big's gaps to handler, screener and screen spot"]] <- cn[slot == "sd" & grepl("^to_", meas)]

  # Screen-wide inputs, one group each
  g[["Time to act"]] <- "screen.tta_now"
  g[["In-game tendencies (5 shares)"]] <- paste0("screen.lsf_", 1:5)
  g[["Closeness (handler to screener, 0-1)"]] <- "screen.closeness"
  g[["Screen set"]] <- "screen.screen_set"
  g[["Position groups (guard, wing, big)"]] <- cn[slot == "switch"]

  # Every input belongs to exactly one group
  g <- lapply(g, intersect, cn)
  left <- setdiff(cn, unlist(g))
  if (length(left)) stop("Inputs in no group: ", paste(left, collapse = " "))
  g[lengths(g) > 0]
}





## ═════════════════════════════════════════════════════════════════════════════
## 02 - PERMUTATION, HELD OUT BY GAME ------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

# Probabilities from the coefficients
softmax_of <- function(Z, beta) {
  e <- cbind(1, Z) %*% beta
  e <- exp(e - apply(e, 1, max))
  e / rowSums(e)
}

# Log loss of one defender's part
part_ll <- function(P, of) {
  lv <- unique(of)
  G <- sapply(lv, function(l) rowSums(P[, of == l, drop = FALSE]))
  -log(G[cbind(seq_len(nrow(P)), match(of[y_te], lv))])
}

# One fold at a time
set.seed(SEED)
res <- list()
for (g in games) {
  # This fold's held-out rows, as turned and mirrored, scaled as in training
  f <- BL$fits[[as.character(g)]]
  ds <- design_for(g)
  te <- graded[X$game_id[graded] == g]
  Dm <- ds$turned[te, , drop = FALSE]
  Dm[, ds$flip_cols] <- -Dm[, ds$flip_cols]
  Zt <- logistic_scale(ds$turned[te, , drop = FALSE], f$scaler, ds$absent[te, , drop = FALSE], ds$pair_ok)
  Zm <- logistic_scale(Dm, f$scaler, ds$absent[te, , drop = FALSE], ds$pair_ok)
  stopifnot(identical(colnames(Zt), f$inputs))

  # Coefficients and the blend reproduce the saved forecasts
  beta <- do.call(cbind, lapply(f$coef[CALLS], function(m) m[c("(Intercept)", f$inputs), 1]))
  wt <- orientation_weight(scr_y[te])
  pred <- function(Zt, Zm) softmax_of(Zt, beta) * wt + softmax_of(Zm, beta) * (1 - wt)
  P0 <- pred(Zt, Zm)
  stopifnot(max(abs(P0 - BL$prob[te, ])) < 1e-6)

  # Losses before shuffling, and the three windows
  y_te <- y[te]
  loss <- function(P) list(joint = -log(P[cbind(seq_along(y_te), y_te)]), guard = part_ll(P, BD_OF), big = part_ll(P, BIG_OF))
  base <- loss(P0)
  off <- X$off[te]
  win <- list(`before the pick frame` = off < 0L, `at -0.4 s` = off == -10L, `pick frame to +1 s` = off >= 0L)

  # Shuffle each group across the held-out rows, averaged over the repeats
  for (gr in names(G <- group_cols(colnames(Zt)))) {
    j <- match(G[[gr]], colnames(Zt))
    rise <- lapply(base, function(b) numeric(length(b)))
    for (r in seq_len(REPEATS)) {
      o <- sample.int(length(te))
      Zt2 <- Zt
      Zm2 <- Zm
      Zt2[, j] <- Zt[o, j]
      Zm2[, j] <- Zm[o, j]
      lp <- loss(pred(Zt2, Zm2))
      for (m in names(rise)) rise[[m]] <- rise[[m]] + (lp[[m]] - base[[m]]) / REPEATS
    }

    # Average the rise per screen in each window
    for (w in names(win)) {
      k <- win[[w]]
      d <- data.table(idx = X$idx[te][k], joint = rise$joint[k], big = rise$big[k], guard = rise$guard[k])
      d <- d[, .(joint = mean(joint), big = mean(big), guard = mean(guard)), by = idx]
      res[[length(res) + 1]] <- d[, `:=`(game_id = g, group = gr, inputs = length(j), window = w)]
    }
  }
  cat("Game", g, "done\n")
}
# Every screen's rises, and the game bootstrap
R <- rbindlist(res)
draws <- replicate(N_BOOT, sample(games, replace = TRUE), simplify = FALSE)
boot_ci <- function(v, game) {
  s <- tapply(v, game, sum)
  n <- tapply(v, game, length)
  b <- vapply(draws, function(k) sum(s[as.character(k)]) / sum(n[as.character(k)]), 0)
  quantile(b, c(0.025, 0.975), names = FALSE)
}

# Rise per window and group, with its interval
imp <- R[, {
  ci <- boot_ci(joint, game_id)
  .(inputs = inputs[1], rise_joint = mean(joint), lo_joint = ci[1], hi_joint = ci[2], rise_big = mean(big), rise_guard = mean(guard),
    games_hurt = sum(tapply(joint, game_id, mean) > 0), screens = .N)
}, by = .(window, group)][order(window, -rise_joint)]

# Save and print
fwrite(imp[, lapply(.SD, function(v) if (is.numeric(v) && !is.integer(v)) round(v, 4) else v)],
       file.path(out_dir, "permutation_importance.csv"))
print(imp[window == "before the pick frame", .(group, inputs, rise = round(rise_joint, 4), lo = round(lo_joint, 4), hi = round(hi_joint, 4),
                                               games_hurt)])
print(dcast(imp, group ~ window, value.var = "rise_joint")[order(-`before the pick frame`)], digits = 3)
print(imp[window == "at -0.4 s", .(group, big = round(rise_big, 4), guard = round(rise_guard, 4))][order(-pmax(big, guard))])





## ═════════════════════════════════════════════════════════════════════════════
## 03 - COEFFICIENTS OF ONE FIT ON ALL TEN GAMES -------------------------------
## ═════════════════════════════════════════════════════════════════════════════

# The design with the position groups of the first fold (every fold's groups are built without its own game;
#   one set is enough for reading directions), the mirror rule, every eligible row, each screen weighted 1.

# One fit on every eligible row, at the folds' median penalty
ds <- design_for(games[1])
D <- logistic_mirror_rule(ds$turned, ds$flip_cols, scr_y)
el <- which(X$eligible)
sc <- logistic_scaler(D, el, ds$flip_cols)
Z <- logistic_scale(D, sc, ds$absent, ds$pair_ok)
lam <- median(vapply(BL$fits, `[[`, 0, "lambda"))
w <- 1 / tabulate(X$idx[el], NS)[X$idx[el]]
fit <- glmnet(Z[el, ], factor(X$call[el], CALLS), family = "multinomial", alpha = 0, weights = w, standardize = FALSE,
              lambda = lam * c(100, 30, 10, 3, 1), type.multinomial = "grouped")

# Coefficients against over + show, largest first
co <- sapply(coef(fit, s = lam)[CALLS], function(m) as.matrix(m)[, 1])
co <- co[-1, , drop = FALSE] - co[-1, CALLS[1]]
cf <- data.table(input = rownames(co), co[, CALLS[-1], drop = FALSE])
cf[, largest := apply(abs(co[, CALLS[-1]]), 1, max)]
cf <- cf[order(-largest)]

# Save and print
fwrite(cf[, lapply(.SD, function(v) if (is.numeric(v)) round(v, 3) else v)], file.path(out_dir, "coefficients.csv"))
print(head(cf, 20), digits = 2)
cat("Wrote", out_dir, "\n")
