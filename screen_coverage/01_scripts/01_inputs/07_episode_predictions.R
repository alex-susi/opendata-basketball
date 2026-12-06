## ═════════════════════════════════════════════════════════════════════════════
# Screen coverage, 01_inputs/07: forecasts on the episode rows (coverage product plan, Phase 5, 2026-11-27).
#   Rscript screen_coverage/01_scripts/01_inputs/07_episode_predictions.R [--workers=8]
#
# Builds every input the models need on the rows Phase 4 made eligible
#   (episode rules version 2 in R/episode_eligibility.R · −2 s to +1.5 s, stopped at the handler's pass,
#   the next screen, a dead ball or the chance end), for all 1,496 five-coverage screens, plus the old cohort's rows
#   (1,463 screens, −2 s to +1 s) so past results still reproduce.
# Then it scores three forecasts on them, each held out by game:
#   live      the frozen live transformer (release live_2026-11-19_switch_positions),
#               its saved networks rerun on the new rows.
#             It was trained on the old rows only, so frames after +1 s and the 33 screens left out of its training are
#               outside its training data
#   logistic  the logistic baseline of 01_inputs/01_logistic_baseline.R, refitted on the eligible rows
#               (each screen weighted 1, spread over its rows).
#             Its level-change inputs need positions 0.24 s back.
#             Where those are missing (early in a possession) they are set to 0
#   so far    the defense's earlier coverages tonight alone (the shares the models take as input), no movement
#
# Checks · the four-player measures, ten-player histories,
#   context and switch-part groups rebuilt here equal the cached ones on the old rows,
#   and the live networks reproduce their saved probabilities there.
#
# On a fresh rebuild the old release folder (02_cache/releases/live_2026-11-19_switch_positions) does not exist.
# Then the live forecast is left empty (NA) and its checks are skipped.
# Nothing on the live site reads that forecast.
#
# The caches are laid out like logistic_per_frame.rds, sequences.rds and positions_live.rds,
#   so a later retraining of the same architecture on these rows (the matched baseline, Phase 5b) can read them.
#
# Writes screen_coverage/02_cache/episodes_v2/ (rows.rds, sequences.rds, positions.rds,
#   predictions.rds) and screen_coverage/03_outputs/evaluation/build_checks.csv.
## ═════════════════════════════════════════════════════════════════════════════

# Repository root, three folders above this script
source_root <- function() {
  args <- commandArgs(FALSE)
  script <- sub("^--file=", "", grep("^--file=", args, value = TRUE))
  normalizePath(file.path(dirname(normalizePath(script)), "..", "..", ".."), winslash = "/")
}
root <- source_root()

# Packages, with four torch threads
suppressPackageStartupMessages({
  library(data.table)
  library(nnet)
  library(parallel)
  library(torch)
})
torch_set_num_threads(4L)

# Helpers
scripts <- file.path(root, "screen_coverage", "01_scripts")
source(file.path(scripts, "R", "past_only.R"))
source(file.path(scripts, "R", "episode_eligibility.R"))
source(file.path(scripts, "R", "seq_transformer.R"))

# Cache and output folders
cache_dir <- file.path(root, "screen_coverage", "02_cache")
ep_dir <- file.path(cache_dir, "episodes_v2")
out_dir <- file.path(root, "screen_coverage", "03_outputs", "evaluation")
dir.create(ep_dir, recursive = TRUE, showWarnings = FALSE)
dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)

# Number of parallel fits (--workers)
targs <- commandArgs(TRUE)
hit <- grep("^--workers=", targs, value = TRUE)
WORKERS <- if (length(hit)) as.integer(sub("^--workers=", "", hit)) else 8L





## ═════════════════════════════════════════════════════════════════════════════
## 01 - SETTINGS AND INPUTS ----------------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

# The frozen release whose forecasts are recomputed here
RELEASE <- "live_2026-11-19_switch_positions"
rel_dir <- file.path(cache_dir, "releases", RELEASE)

# Logistic settings: position lag, weight decay, the five coverages and the inputs
VLAG <- 6L
DECAY <- 1
CALLS <- c("over + show", "over + drop", "under + drop", "under + show", "switch")
GEOM <- c("d_hs", "d_bd", "d_sd", "d_def", "bd_lvl", "sd_lvl", "h_lvl", "s_hoop", "bd_lvl_v", "sd_lvl_v", "tta_now")
CLOSE <- paste0(setdiff(GEOM, c("d_hs", "tta_now")), "_close")
LSF <- paste0("lsf_", seq_along(CALLS))
FEATS <- c(GEOM, LSF, "closeness", CLOSE)
# Stored history frames now reach +2 s so every row up to the window end has its own frame.
BASE_OFFS <- min(SEQ_BASE_OFFS):max(END_CANDIDATES)
POS_OFFS <- (min(BASE_OFFS) - 2L * SEQ_STEP):max(BASE_OFFS)
TOL <- 1e-5

E <- readRDS(file.path(cache_dir, "eligibility_rows.rds"))
stopifnot(identical(E$rules, EPISODE_RULES))
cached <- readRDS(file.path(cache_dir, "per_frame_features.rds"))
L <- readRDS(file.path(cache_dir, "logistic_per_frame.rds"))
SQ <- readRDS(file.path(cache_dir, "sequences.rds"))
# The frozen 2026-11-19 model (release live_2026-11-19_switch_positions) and its position groups
#   (positions_live.rds) exist only where the project's earlier models were run
#   (zz_Archive/33_promote_switch_positions.R and zz_Archive/34_freeze_release.R).
# Without them this step skips the check and the forecasts that need them
#   (sections 05 and 06) and still builds every episode cache.
HAS_RELEASE <- dir.exists(rel_dir)
POS <- if (HAS_RELEASE) readRDS(file.path(cache_dir, "positions_live.rds")) else NULL

# Positions by fold, and checks that the caches agree
PBF <- readRDS(file.path(cache_dir, "experiments", "personnel", "positions_by_fold.rds"))
stopifnot(identical(cached$rules, PAST_ONLY_RULES), identical(L$rules, PAST_ONLY_RULES), identical(SQ$screen_ids, L$P$id))

# Every screen, the five-coverage screens, the games, and a bundle loader
Pall <- cached$P[order(game_id, f0)]
P5 <- Pall[call %in% CALLS]
games <- sort(unique(P5$game_id))
bundle <- function(g) readRDS(file.path(root, "web", "cache", "explore", sprintf("bundle_%d.rds", g)))





## ═════════════════════════════════════════════════════════════════════════════
## 02 - SCREENS AND ROWS -------------------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

# Screens: the old cohort in its cached order, then the screens it left out, in game order.
S <- rbind(P5[match(L$P$id, id)], P5[!id %in% L$P$id])
S[, `:=`(idx = .I, old_cohort = id %in% L$P$id)]
NS <- nrow(S)
# Rows: every eligible (screen, frame) under the chosen end, and every old-cohort row.
el <- E$rows[!is.na(call), .(id, off, reason)]
R <- rbind(el[reason == "eligible", .(id, off)], L$X[, .(id, off)])
R <- unique(R)

# Join each row's reason, eligibility, old-cohort flag and its screen
R <- merge(R, el, by = c("id", "off"), all.x = TRUE)
R[, eligible := !is.na(reason) & reason == "eligible"]
R[, old_row := paste(id, off) %in% L$X[, paste(id, off)]]
R <- merge(R, S[, .(id, idx, game_id, call, def_team, f0)], by = "id")
R[, frame := f0 + off]
setorder(R, idx, off)

# Report the counts
cat(sprintf("Screens %d (old cohort %d) · rows %d (eligible %d, old cohort %d, both %d)\n", NS, sum(S$old_cohort),
            nrow(R), sum(R$eligible), sum(R$old_row), sum(R$eligible & R$old_row)))





## ═════════════════════════════════════════════════════════════════════════════
## 03 - FOUR-PLAYER MEASURES AND CONTEXT ---------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

# The cache covers −2 s to +1 s for every screen.
# Later frames are measured here with the same function.
late <- R[off > max(cached$Fe$off), .(id, off, game_id)]
Fl <- rbindlist(lapply(games, function(g) {
  B <- bundle(g)
  q <- late[game_id == g]
  if (!nrow(q)) return(NULL)
  p <- S[match(q$id, id)]
  cbind(off = q$off, four_player_features(B, p, p$f0 + q$off, VLAG))
}))

# Cached and late measures together, one row per prediction row
Fe <- rbind(cached$Fe[id %in% S$id], Fl, use.names = TRUE)
X <- merge(R, Fe[, !c("frame"), with = FALSE], by = c("id", "off"), all.x = TRUE)
setorder(X, idx, off)
stopifnot(nrow(X) == nrow(R), !anyNA(X$d_hs))

# Missing level changes count as 0, and the time-left and closeness inputs
X[, lvl_v_missing := is.na(bd_lvl_v) | is.na(sd_lvl_v)]
X[is.na(bd_lvl_v), bd_lvl_v := 0]
X[is.na(sd_lvl_v), sd_lvl_v := 0]
X[, tta_now := pmin(sc_now, gc_now, 24, na.rm = TRUE)]
X[is.na(sc_now), sc_now := 24]
X[, closeness := 1 / (1 + d_hs / 5)]
for (v in setdiff(GEOM, c("d_hs", "tta_now"))) set(X, j = paste0(v, "_close"), value = X[[v]] * X$closeness)

# Defense so far at each row's frame, as shares and logs
SF <- so_far_shares(P5, X, CALLS)
for (k in seq_along(CALLS)) {
  set(X, j = paste0("so_far_", k), value = SF[, k])
  set(X, j = LSF[k], value = log(SF[, k]))
}
cat(sprintf("Eligible rows whose level-change inputs were set to 0: %d\n", X[eligible == TRUE, sum(lvl_v_missing)]))
# Check · on the old rows the measures equal the cached ones.
chk_cols <- c(GEOM, LSF, "closeness")
m <- match(X[old_row == TRUE, paste(id, off)], L$X[, paste(id, off)])
dx <- max(abs(as.matrix(X[old_row == TRUE, ..chk_cols]) - as.matrix(L$X[m, ..chk_cols])))
cat(sprintf("Old rows, largest difference in the logistic inputs: %.2e\n", dx))
checks <- data.table(check = "logistic inputs on old rows", value = dx, pass = dx < TOL)





## ═════════════════════════════════════════════════════════════════════════════
## 04 - TEN-PLAYER HISTORIES ---------------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

# Rosters and the ten players' positions, game by game
roster <- matrix(NA_integer_, NS, 10L)
roster[, 1:4] <- as.matrix(S[, .(H, S, BD, SD)])
PX <- PY <- array(NA_real_, c(NS, length(POS_OFFS), 10L))
for (g in games) {
  B <- bundle(g)
  s <- which(S$game_id == g)
  roster[s, 5:10] <- other_six(B, S[s], S$f0[s] + min(DOMAIN_START, -50L))
  pos <- ten_player_positions(B, S[s], roster[s, , drop = FALSE], POS_OFFS)
  PX[s, , ] <- pos$PX
  PY[s, , ] <- pos$PY
}

# Histories, contact memory and the context inputs
base <- sequence_base(PX, PY, POS_OFFS, BASE_OFFS, SEQ_STEP)
mem <- contact_memory(PX, PY, X$idx, X$off, POS_OFFS)
ctx <- cbind(as.matrix(X[, c("tta_now", LSF), with = FALSE]), closeness = X$closeness, hs_min = mem[, 1], since_hs_min = mem[, 2])
ctx[is.na(ctx[, "hs_min"]), "hs_min"] <- X$d_hs[is.na(ctx[, "hs_min"])]
ctx[is.na(ctx[, "since_hs_min"]), "since_hs_min"] <- 0
stopifnot(!anyNA(ctx), !anyNA(base))
# Checks · old screens keep their roster and stored histories, old rows their context.
old <- which(S$old_cohort)
same_roster <- identical(roster[old, ], SQ$roster)
shared <- match(SQ$base_offs, BASE_OFFS)
db <- max(abs(base[old, shared, , ] - SQ$base))
ro <- which(X$old_row)
dc <- max(abs(ctx[ro, ] - SQ$ctx[match(X[ro, paste(id, off)], L$X[, paste(id, off)]), ]))
cat(sprintf("Old screens · same roster %s · largest history difference %.2e · largest context difference %.2e\n",
            same_roster, db, dc))
checks <- rbind(checks, data.table(check = c("roster on old screens", "histories on old screens", "context on old rows"),
                                   value = c(as.numeric(!same_roster), db, dc), pass = c(same_roster, db < TOL, dc < TOL)))





## ═════════════════════════════════════════════════════════════════════════════
## 05 - SWITCH-PART GROUPS PER FOLD --------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

# Each fold's guard / wing / big for the four screen players, in its most likely group (01_inputs/06_build_personnel.R),
#   a player without one getting an even split (so the first group).
aliases <- fread(file.path(root, "data", "player_id_aliases.csv"))
canon <- function(id) {
  m <- aliases$canonical_player_id[match(id, aliases$player_id)]
  fifelse(is.na(m), id, m)
}

# Each fold's most likely group for every roster slot
pos_cols <- c("p_guard", "p_wing", "p_big")
roster_c <- matrix(canon(roster), NS)
pos_hard <- lapply(PBF$folds, function(f) {
  m <- match(roster_c, f$pid)
  a <- array(1 / 3, c(NS, 10L, 3L), dimnames = list(NULL, NULL, pos_cols))
  for (k in 1:3) {
    v <- f[[pos_cols[k]]][m]
    v[is.na(v)] <- 1 / 3
    a[, , k] <- v
  }
  top <- apply(a, c(1, 2), which.max)
  h <- array(0, dim(a), dimnames = dimnames(a))
  for (k in 1:3) h[, , k] <- (top == k) * 1
  h
})

# Check against the frozen release's groups when it is there
if (HAS_RELEASE) {
  dp <- max(vapply(names(POS$pos), function(g) max(abs(pos_hard[[g]][old, 1:4, ] - POS$pos[[g]])), 0))
  cat(sprintf("Switch-part groups on old screens, largest difference %.0f\n", dp))
  checks <- rbind(checks, data.table(check = "switch-part groups on old screens", value = dp, pass = dp == 0))
}

# Save the rows, sequences and positions
saveRDS(list(P = S, X = X, calls = CALLS, episode_rules = EPISODE_RULES, rules = PAST_ONLY_RULES, made = format(Sys.time())),
        file.path(ep_dir, "rows.rds"))
saveRDS(list(base = base, base_offs = BASE_OFFS, step = SEQ_STEP, feats = SEQ_FEATS, flip = SEQ_FLIP, ctx = ctx,
             roster = roster, screen_ids = S$id, rules = PAST_ONLY_RULES, episode_rules = EPISODE_RULES),
        file.path(ep_dir, "sequences.rds"))
saveRDS(list(pos = lapply(pos_hard, function(a) a[, 1:4, , drop = FALSE]), pos_hard = pos_hard, cols = pos_cols,
             screen_ids = S$id, rules = PAST_ONLY_RULES), file.path(ep_dir, "positions.rds"))





## ═════════════════════════════════════════════════════════════════════════════
## 06 - THE FROZEN LIVE MODEL --------------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

# Histories as one flat matrix, and empty live forecasts
flat <- matrix(base, nrow = NS * length(BASE_OFFS))
live <- list(prob = matrix(NA_real_, nrow(X), 5), heads = matrix(NA_real_, nrow(X), 3))
if (HAS_RELEASE) {
  # Each game: load its frozen networks and score its rows
  for (g in games) {
    o <- readRDS(file.path(rel_dir, "tf", sprintf("seqheads_%d.rds", g)))
    nets <- lapply(file.path(rel_dir, "tf", basename(o$nets)), torch_load)
    for (n in nets) n$eval()
    pa <- pos_hard[[as.character(g)]]
    rows <- which(X$game_id == g)
    # Average the networks' forecasts, 2,000 rows at a time
    for (r in split(rows, ceiling(seq_along(rows) / 2000))) {
      h <- seq_history(flat, NS, X$idx[r], X$off[r], o$k_steps, BASE_OFFS, SEQ_STEP, SEQ_FEATS, SEQ_FLIP)
      xt <- standardise_history(h, o$norm)
      ct <- torch_tensor(scale(ctx[r, , drop = FALSE], o$norm$cmu, o$norm$csd))
      st <- torch_tensor(do.call(cbind, lapply(1:4, function(s) pa[X$idx[r], s, , drop = TRUE])))
      outs <- lapply(nets, function(n) with_no_grad(n(xt, ct, st)))
      live$prob[r, ] <- Reduce(`+`, lapply(outs, function(lg) as_array(joint_logp(lg)$exp()))) / length(nets)
      live$heads[r, ] <- Reduce(`+`, lapply(outs, function(lg) as_array(torch_sigmoid(lg)))) / length(nets)
    }
    # Check · the saved held-out probabilities come back on the old rows.
    ro <- which(X$game_id == g & X$old_row)
    saved <- o$prob[match(X[ro, paste(id, off)], L$X[o$rows, paste(id, off)]), , drop = FALSE]
    d <- max(abs(live$prob[ro, ] - saved))
    cat(sprintf("Live model, game %d · %d rows · largest difference from the saved probabilities on old rows %.2e\n",
                g, length(rows), d))
    checks <- rbind(checks, data.table(check = sprintf("live probabilities, game %d", g), value = d, pass = d < TOL))
  }

  # Every row has a forecast that sums to 1
  stopifnot(!anyNA(live$prob), all(abs(rowSums(live$prob) - 1) < 1e-5))
} else {
  cat("No frozen release in", rel_dir, "so its forecasts are left empty (NA) in predictions.rds\n")
}





## ═════════════════════════════════════════════════════════════════════════════
## 07 - LOGISTIC BASELINE REFITTED ON THE ELIGIBLE ROWS ------------------------
## ═════════════════════════════════════════════════════════════════════════════

# One fit per held-out game on the other nine games' eligible rows, each screen weighted 1 over its rows.
# Scored on every row of the held-out game (eligible and old).
fit_predict <- function(train, test, feats, calls, decay) {
  Xtr <- as.matrix(train[, ..feats])
  mu <- colMeans(Xtr)
  sdv <- apply(Xtr, 2, sd)
  sdv[sdv == 0] <- 1
  dtr <- data.frame(y = factor(train$call, calls), scale(Xtr, mu, sdv))
  w <- 1 / train[, .N, by = idx][match(train$idx, idx)]$N
  fit <- nnet::multinom(y ~ ., data = dtr, weights = w, decay = decay, trace = FALSE, maxit = 2000)
  predict(fit, newdata = data.frame(scale(as.matrix(test[, ..feats]), mu, sdv)), type = "probs")[, calls, drop = FALSE]
}
cl <- makeCluster(min(WORKERS, length(games)))

# Fit the ten held-out games in parallel
invisible(clusterEvalQ(cl, suppressPackageStartupMessages(library(data.table))))
XL <- X[, c("idx", "game_id", "call", "eligible", FEATS), with = FALSE]
clusterExport(cl, c("XL", "fit_predict", "FEATS", "CALLS", "DECAY"))
res <- parLapply(cl, games, function(g) {
  list(rows = which(XL$game_id == g),
       P = fit_predict(XL[game_id != g & eligible == TRUE], XL[game_id == g], FEATS, CALLS, DECAY))
})
stopCluster(cl)
lg <- matrix(NA_real_, nrow(X), 5)

# Collect the logistic forecasts, and the "so far" shares
for (r in res) lg[r$rows, ] <- r$P
stopifnot(!anyNA(lg))
sofar <- as.matrix(X[, paste0("so_far_", seq_along(CALLS)), with = FALSE])
saveRDS(list(rows = X[, .(id, idx, off, game_id, call, eligible, old_row, reason)], calls = CALLS,

             # Save the forecasts, then the checks
             prob = list(live = live$prob, logistic = lg, so_far = sofar), heads = live$heads,
             release = if (HAS_RELEASE) RELEASE else NA_character_, episode_rules = EPISODE_RULES, rules = PAST_ONLY_RULES,
             made = format(Sys.time())),
        file.path(ep_dir, "predictions.rds"))
fwrite(checks, file.path(out_dir, "build_checks.csv"))
print(checks)
if (!all(checks$pass)) stop("A build check failed, see build_checks.csv")
cat("Wrote", ep_dir, "\n")
