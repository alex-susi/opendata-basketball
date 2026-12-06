## ═════════════════════════════════════════════════════════════════════════════
# Screen coverage, 01_inputs/08: the Phase 6 experiments B4, B2 and B5, inputs and checks (coverage product plan,
#   2026-11-27).
#   Rscript screen_coverage/01_scripts/01_inputs/08_coverage_experiments.R
#
# Each experiment changes one thing against the matched baseline (the live architecture retrained on the episode rows,
#   02_models/02_train_transformer.R --data=episodes_v2):
#   B4  show | over and show | under in place of one show number (--dep-show)
#   B2  each screen defender's relationship to the handler and to the screener as 14 extra channels (--pairs,
#         R/pair_geometry.R)
#   B5  the ten players compared at every history step first, then each player along time (--order=space_first)
# This script builds B2's history cache and runs the checks the plan asks for before any training:
#   B4  copied weights give the one-show model's probabilities exactly, and both show numbers receive gradient
#   B2  pair channels match raw-coordinate geometry, closing speed has one sign convention,
#         stationary and missing pairs behave, and channels at a frame ignore every later frame
#   B5  the readout keeps player identity (reordering the other three attackers changes nothing) and the rearranged
#         model has the same number of weights
#   all parameter count and prediction time per 2,000 rows
# Training commands (live flags --personnel --positions=hard --pos-into=switch --memory=no,
#   starts 1-4) and results are in docs/project/coverage_experiments.md.
#
# The B4 and B5 checks need the trained matched baseline (coverage_product/matched_v2_s1-4).
# On a fresh rebuild it does not exist, so they are skipped and only the B2 cache and its checks are made.
# The live model needs only B2.
#
# Writes screen_coverage/02_cache/episodes_v2/sequences_pairs.rds and
#   screen_coverage/03_outputs/experiments_phase6/checks.csv.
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
  library(torch)
})
torch_set_num_threads(4L)

# Helpers, folders and the check log
scripts <- file.path(root, "screen_coverage", "01_scripts")
source(file.path(scripts, "R", "past_only.R"))
source(file.path(scripts, "R", "seq_transformer.R"))
source(file.path(scripts, "R", "pair_geometry.R"))
ep_dir <- file.path(root, "screen_coverage", "02_cache", "episodes_v2")
run_dir <- file.path(root, "screen_coverage", "02_cache", "experiments", "coverage_product")
out_dir <- file.path(root, "screen_coverage", "03_outputs", "experiments_phase6")
dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)

# Each check is printed and kept in one table
TOL <- 1e-5
checks <- data.table(experiment = character(), check = character(), value = numeric(), pass = logical())
note <- function(e, chk, v, ok) {
  checks <<- rbind(checks, data.table(experiment = e, check = chk, value = v, pass = ok))
  cat(sprintf("%-3s %-62s %10.3g  %s\n", e, chk, v, if (ok) "pass" else "FAIL"))
}





## ═════════════════════════════════════════════════════════════════════════════
## 01 - B2 HISTORY CACHE -------------------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

# Episode sequences and rows
SQ <- readRDS(file.path(ep_dir, "sequences.rds"))
RW <- readRDS(file.path(ep_dir, "rows.rds"))
stopifnot(identical(SQ$screen_ids, RW$P$id))

# Add the pair channels after the movement features and save the B2 cache
pc <- pair_channels(SQ$base, SQ$step)
nb <- dim(SQ$base)
base2 <- array(c(SQ$base, pc), c(nb[1:3], nb[4] + length(PAIR_FEATS)),
               dimnames = list(NULL, NULL, NULL, c(SQ$feats, PAIR_FEATS)))
SQ2 <- SQ
SQ2$base <- base2
SQ2$feats <- c(SQ$feats, PAIR_FEATS)
SQ2$flip <- c(SQ$flip, PAIR_FLIP)
SQ2$masked <- PAIR_MASKED
SQ2$pair_version <- PAIR_VERSION
saveRDS(SQ2, file.path(ep_dir, "sequences_pairs.rds"))
cat(sprintf("B2 cache · %s (screens x frames x players x channels)\n", paste(dim(base2), collapse = " x ")))





## ═════════════════════════════════════════════════════════════════════════════
## 02 - B2 CHECKS --------------------------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

# Against raw coordinates: the stored x, y of the two players at the frame, and 0.2 s earlier from the bundle.
set.seed(1)
P <- RW$P
pick <- sample(which(rowSums(pc[, , 3, "to_h_ok"]) > 0), 40)
raw_err <- 0
for (i in pick) {
  B <- readRDS(file.path(root, "web", "cache", "explore", sprintf("bundle_%d.rds", P$game_id[i])))
  # First stored frame where the pair is present, and the two players' raw positions there and 0.2 s earlier
  b <- which(pc[i, , 3, "to_h_ok"] == 1)[1]
  fr <- P$f0[i] + SQ$base_offs[b]
  h <- pos_past(B, c(fr, fr - SQ$step), c(P$H[i], P$H[i]))
  d <- pos_past(B, c(fr, fr - SQ$step), c(P$BD[i], P$BD[i]))

  # Largest gap from the cached distance and closing speed
  dist_now <- sqrt((h$x[1] - d$x[1])^2 + (h$y[1] - d$y[1])^2)
  dist_bef <- sqrt((h$x[2] - d$x[2])^2 + (h$y[2] - d$y[2])^2)
  raw_err <- max(raw_err, abs(dist_now - pc[i, b, 3, "to_h_d"]),
                 abs((dist_bef - dist_now) / (SQ$step / FPS) - pc[i, b, 3, "to_h_close"]))
}
note("B2", "distance and closing speed match raw coordinates (40 frames)", raw_err, raw_err < 1e-6)
# Sign · a defender running at a still attacker closes (positive), one running away separates (negative).
toy <- array(0, c(2, 1, 10, length(SEQ_FEATS)), dimnames = list(NULL, NULL, NULL, SEQ_FEATS))
toy[, , 1:4, "present"] <- 1
toy[, , 1, "x"] <- 0
toy[, , 3, "x"] <- c(10, 10)
toy[, , 3, "vx"] <- c(-5, 5)
tp <- pair_channels(toy, SQ$step)
note("B2", "closing speed +5 ft/s toward, -5 ft/s away", max(abs(tp[, 1, 3, "to_h_close"] - c(5, -5))),
     isTRUE(all.equal(tp[, 1, 3, "to_h_close"], c(5, -5))))
# Stationary and stacked players · distance 0 and no motion give finite zeros.
toy2 <- toy[1, , , , drop = FALSE]
toy2[, , 3, c("x", "vx")] <- 0
tp2 <- pair_channels(toy2, SQ$step)
note("B2", "stacked, still players give finite zeros", max(abs(tp2[, , 3, ])), all(is.finite(tp2)) && tp2[1, 1, 3, "to_h_ok"] == 1)
# Missing · a pair with either player absent is all zeros with ok = 0.
miss <- SQ$base[, , 3, "present"] == 0 | SQ$base[, , 1, "present"] == 0
mz <- max(abs(pc[, , 3, paste0("to_h_", PAIR_STEMS)][rep(miss, length(PAIR_STEMS))]))
note("B2", "missing pairs are zero with ok = 0", mz, mz == 0 && all(pc[, , 3, "to_h_ok"][miss] == 0))
note("B2", "rows other than the two defenders are zero", max(abs(pc[, , -(3:4), ])), max(abs(pc[, , -(3:4), ])) == 0)
# Past-only · scrambling every stored frame after frame b leaves the channels at b and before unchanged.
b <- match(0L, SQ$base_offs)
scr <- SQ$base
later <- (b + 1):dim(scr)[2]
scr[, later, , ] <- scr[sample(dim(scr)[1]), later, , ]
pc_s <- pair_channels(scr, SQ$step)
dpo <- max(abs(pc_s[, 1:b, , ] - pc[, 1:b, , ]))
note("B2", "channels up to a frame ignore every later frame", dpo, dpo == 0)
rm(scr, pc_s)





## ═════════════════════════════════════════════════════════════════════════════
## 03 - B4 AND B5 CHECKS ON A TRAINED MATCHED NETWORK --------------------------
## ═════════════════════════════════════════════════════════════════════════════

# The B4 and B5 checks run on a trained matched network (02_cache/experiments/coverage_product/matched_v2_s1-4,
#   built while the project went through its earlier models).
# A fresh clone has none, so it skips sections 03 and 04 and still writes the B2 cache and its checks.
fold <- 114243L
HAS_MATCHED <- file.exists(file.path(run_dir, "matched_v2_s1-4", sprintf("seqheads_%d.rds", fold)))
if (HAS_MATCHED) {
  # One trained network of the matched run, on the first fold
  o <- readRDS(file.path(run_dir, "matched_v2_s1-4", sprintf("seqheads_%d.rds", fold)))
  net0 <- torch_load(o$nets[1])
  net0$eval()

  # Inputs for the first 2,000 rows of that fold
  POS <- readRDS(file.path(ep_dir, "positions.rds"))
  X <- RW$X
  NS <- dim(SQ$base)[1]
  flat <- matrix(SQ$base, nrow = NS * dim(SQ$base)[2])
  r <- head(o$rows, 2000)
  inputs <- function(r, sq = SQ, fl = flat, norm = o$norm) {
    h <- seq_history(fl, NS, X$idx[r], X$off[r], o$k_steps, sq$base_offs, sq$step, sq$feats, sq$flip)
    list(x = standardise_history(h, norm), c = torch_tensor(scale(sq$ctx[r, , drop = FALSE], o$norm$cmu, o$norm$csd)),
         s = torch_tensor(do.call(cbind, lapply(1:4, function(k) POS$pos[[as.character(fold)]][X$idx[r], k, , drop = TRUE]))))
  }

  # Baseline probabilities
  I <- inputs(r)
  p0 <- as_array(with_no_grad(joint_logp(net0(I$x, I$c, I$s))$exp()))
  NF <- dim(SQ$base)[4]
  # B4 · a dependent-show network carrying the trained weights, show | under copied from show | over.
  torch_manual_seed(1)
  net4 <- seq_heads_transformer(n_feat = NF, n_ctx = ncol(SQ$ctx), n_steps = o$k_steps, n_sw = 12L, split = TRUE, dep_show = TRUE)

  # Copy every weight, with the extra show row copied from show | over
  sd0 <- net0$state_dict()
  sd4 <- net4$state_dict()
  for (k in names(sd0)) {
    if (k %in% c("cov_head.3.weight", "cov_head.3.bias")) {
      v <- sd0[[k]]
      sd4[[k]] <- if (grepl("weight", k)) torch_cat(list(v, v[2, , drop = FALSE]), dim = 1) else torch_cat(list(v, v[2]$view(1)), dim = 1)
    } else sd4[[k]] <- sd0[[k]]
  }

  # Same forecasts as the original network
  net4$load_state_dict(sd4)
  net4$eval()
  p4 <- as_array(with_no_grad(joint_logp(net4(I$x, I$c, I$s))$exp()))
  note("B4", "copied weights give the one-show probabilities", max(abs(p4 - p0)), max(abs(p4 - p0)) < TOL)
  note("B4", "five probabilities sum to 1", max(abs(rowSums(p4) - 1)), max(abs(rowSums(p4) - 1)) < TOL)
  # A freshly built B4 network starts with both show numbers equal.
  torch_manual_seed(2)
  fresh <- seq_heads_transformer(n_feat = NF, n_ctx = ncol(SQ$ctx), n_steps = o$k_steps, n_sw = 12L, split = TRUE, dep_show = TRUE)
  fresh$eval()
  lg <- as_array(with_no_grad(fresh(I$x, I$c, I$s)))
  note("B4", "a new network starts with show | over = show | under", max(abs(lg[, 3] - lg[, 4])), max(abs(lg[, 3] - lg[, 4])) < 1e-6)
  # Gradient reaches both show numbers once over and under coverages are both in the batch.
  fresh$train()
  y <- torch_tensor(match(X$call[r], RW$calls), dtype = torch_long())
  loss <- -joint_logp(fresh(I$x, I$c, I$s))$gather(2, y$unsqueeze(2))$mean()
  loss$backward()
  gw <- as_array(fresh$cov_head[[4]]$weight$grad)
  note("B4", "gradient on show | over (row norm)", sqrt(sum(gw[2, ]^2)), sqrt(sum(gw[2, ]^2)) > 0)
  note("B4", "gradient on show | under (row norm)", sqrt(sum(gw[3, ]^2)), sqrt(sum(gw[3, ]^2)) > 0)
  # B5 · same number of weights, and the readout keeps player identity: reordering the other three attackers (rows 5-7,
  #   the same role) leaves the probabilities unchanged in both orders.

  # Count weights, then build the space-first network
  count <- function(n) sum(vapply(n$parameters, function(p) p$numel(), 0))
  torch_manual_seed(3)
  net5 <- seq_heads_transformer(n_feat = NF, n_ctx = ncol(SQ$ctx), n_steps = o$k_steps, n_sw = 12L, split = TRUE, order = "space_first")
  note("B5", "weights, space first minus time first", count(net5) - count(net0), count(net5) == count(net0))
  net5$eval()

  # Swap rows 5-7 and compare the forecasts
  perm <- c(1:4, 6, 7, 5, 8:10)
  for (nm in c("time_first", "space_first")) {
    n <- if (nm == "space_first") net5 else net0
    a <- as_array(with_no_grad(joint_logp(n(I$x, I$c, I$s))$exp()))
    b2 <- as_array(with_no_grad(joint_logp(n(I$x[, perm, , ], I$c, I$s))$exp()))
    note("B5", sprintf("reordering the other attackers changes nothing (%s)", nm), max(abs(a - b2)), max(abs(a - b2)) < TOL)
  }
  # B5 · changing only the oldest history step of one player changes the output (the time steps are used),
  #   and never NaN.
  xb <- I$x$clone()
  xb[, 1, 9, ] <- xb[, 1, 9, ] + 1
  d9 <- max(abs(as_array(with_no_grad(net5(xb, I$c, I$s))) - as_array(with_no_grad(net5(I$x, I$c, I$s)))))
  note("B5", "the oldest history step reaches the output", d9, d9 > 0)
}





## ═════════════════════════════════════════════════════════════════════════════
## 04 - SIZE AND SPEED ---------------------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

if (HAS_MATCHED) {
  # Pair channels with neutral scaling for the new channels
  flat2 <- matrix(SQ2$base, nrow = NS * dim(SQ2$base)[2])
  norm2 <- list(mu = c(o$norm$mu, rep(0, length(PAIR_FEATS))), sdv = c(o$norm$sdv, rep(1, length(PAIR_FEATS))),
                feats = SQ2$feats, masked = PAIR_MASKED)
  I2 <- inputs(r, SQ2, flat2, norm2)

  # A fresh B2 network runs and gives finite forecasts
  torch_manual_seed(4)
  net2 <- seq_heads_transformer(n_feat = length(SQ2$feats), n_ctx = ncol(SQ$ctx), n_steps = o$k_steps, n_sw = 12L, split = TRUE)
  net2$eval()
  p2 <- as_array(with_no_grad(joint_logp(net2(I2$x, I2$c, I2$s))$exp()))
  note("B2", "forward pass is finite with the pair channels", sum(!is.finite(p2)), all(is.finite(p2)))

  # Seconds per forward pass, three passes averaged
  speed <- function(n, I) {
    t0 <- Sys.time()
    for (k in 1:3) with_no_grad(n(I$x, I$c, I$s))
    as.numeric(Sys.time() - t0, units = "secs") / 3
  }

  # Size and speed of each network
  size <- data.table(model = c("matched baseline", "B4", "B2", "B5"), weights = c(count(net0), count(net4), count(net2), count(net5)),
                     seconds_per_2000_rows = round(c(speed(net0, I), speed(net4, I), speed(net2, I2), speed(net5, I)), 3))
  print(size)
  fwrite(size, file.path(out_dir, "size_and_speed.csv"))
} else {
  cat("No matched network in", run_dir, "so the B4 and B5 checks and the size table are skipped\n")
}

# Save the checks
fwrite(checks, file.path(out_dir, "checks.csv"))
if (!all(checks$pass)) stop("A check failed, see checks.csv")
cat("All checks pass. Wrote", out_dir, "\n")
