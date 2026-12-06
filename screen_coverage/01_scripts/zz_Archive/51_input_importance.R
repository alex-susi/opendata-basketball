## ═════════════════════════════════════════════════════════════════════════════
# Screen coverage, step 51: how much the live model leans on each input, without retraining (owner, 2026-11-29).
#   Rscript screen_coverage/01_scripts/51_input_importance.R --game=<id> [--repeats=3] [--threads=4]
#   Rscript screen_coverage/01_scripts/51_input_importance.R --summarise
#
# The live networks (trailing B2, 02_cache/tf/, four starts per held-out game) are rerun on each game's own held-out
# episode rows with one input changed, and the joint log loss is compared with the unchanged rerun. Nothing is
# retrained. Three kinds of change:
#   scramble   the input (or group of inputs) is shuffled across the game's rows, all 10 players and all 9 moments of
#              a row moving together. A player missing at a moment keeps the missing value (0). Repeated --repeats
#              times with different shuffles and averaged per row
#   zero       the input is set to 0, the value the model sees for a missing player
#   swap       a rate input is replaced by the same rate worked out from the history the model already sees, one
#              moment (0.2 s) apart:
#                accel     (speed at this moment - speed one moment earlier) / 0.2 s, capped at 40 ft/s2
#                turn      angle between the velocity at this moment and one moment earlier, 0 under 1 ft/s
#                lvl_v     (level at this moment - level one moment earlier) / 0.2 s
#                to_h/to_s close  (distance one moment earlier - distance at this moment) / 0.2 s
#              The oldest moment has nothing earlier in the history and keeps its value. A swap keeps the
#              information in the history and only changes its form, so a small rise says the input adds nothing
#              the history does not already carry
#
# What it measures · how much the fitted model uses an input. It does not measure what a model retrained without
# the input would lose, since a retrained model can pick up the same signal from an overlapping input. A small rise
# under scrambling means the input can be dropped fairly safely. A large one is ambiguous.
#
# Scored like 50_spacing_compare.R · each screen counts once per window (its eligible frames averaged with the
# window's weights), the rise is perturbed minus unchanged, intervals resample whole games (2,000 draws). An input
# counts as mattering only if the rise beats live's start-to-start noise (experiments_spacing/windows.csv).
#
# --game writes 02_cache/experiments/input_importance/losses_<game>.rds. --summarise writes
# screen_coverage/03_outputs/input_importance/ (importance.csv, swap_agreement.csv, rerun_check.csv).
## ═════════════════════════════════════════════════════════════════════════════

source_root <- function() {
  args <- commandArgs(FALSE)
  script <- sub("^--file=", "", grep("^--file=", args, value = TRUE))
  normalizePath(file.path(dirname(normalizePath(script)), "..", "..", ".."), winslash = "/")
}
root <- source_root()
suppressPackageStartupMessages(library(data.table))
scripts <- file.path(root, "screen_coverage", "01_scripts")
source(file.path(scripts, "R", "past_only.R"))
source(file.path(scripts, "R", "pair_geometry.R"))
source(file.path(scripts, "R", "window_weights.R"))
arg <- function(name, default = NA_character_) {
  hit <- grep(paste0("^--", name, "(=|$)"), commandArgs(TRUE), value = TRUE)
  if (!length(hit)) return(default)
  sub(paste0("^--", name, "=?"), "", hit[1])
}
cache_dir <- file.path(root, "screen_coverage", "02_cache")
ep_dir <- file.path(cache_dir, "episodes_v2")
tf_dir <- file.path(cache_dir, "tf")
loss_dir <- file.path(cache_dir, "experiments", "input_importance")
out_dir <- file.path(root, "screen_coverage", "03_outputs", "input_importance")
dir.create(loss_dir, recursive = TRUE, showWarnings = FALSE)
dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)
GAME <- arg("game")
REPEATS <- as.integer(arg("repeats", "3"))
REPS <- 2000L
MAX_ACCEL <- TRAIL_MAX_ACCEL





## ═════════════════════════════════════════════════════════════════════════════
## 01 - THE CHANGES ------------------------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

# Each change names the player inputs (history channels), context inputs or position groups it touches.
pairs_of <- function(who, stems) paste0(who, "_", stems)
SCRAMBLE <- list(
  position = c("x", "y"),
  to_screener = c("rel_x", "rel_y"),
  to_handler = c("rel_h_x", "rel_h_y"),
  hoop_dist = "hoop_dist",
  level = "lvl",
  velocity = c("vx", "vy"),
  speed = "speed",
  accel = "accel",
  turn = "turn",
  level_speed = "lvl_v",
  level_hold = "lvl_hold",
  speed_accel = c("speed", "accel"),
  all_rates = c("speed", "accel", "turn", "lvl_v"),
  all_motion = c("vx", "vy", "speed", "accel", "turn", "lvl_v"),
  pair_h_position = pairs_of("to_h", c("x", "y")),
  pair_h_distance = "to_h_d",
  pair_h_velocity = pairs_of("to_h", c("vx", "vy")),
  pair_h_close = "to_h_close",
  pair_s_position = pairs_of("to_s", c("x", "y")),
  pair_s_distance = "to_s_d",
  pair_s_velocity = pairs_of("to_s", c("vx", "vy")),
  pair_s_close = "to_s_close",
  all_pairs = setdiff(PAIR_FEATS, c("to_h_ok", "to_s_ok")),
  ctx_time_to_act = "ctx:tta_now",
  ctx_so_far = paste0("ctx:lsf_", 1:5),
  ctx_closeness = "ctx:closeness",
  ctx_hs_min = c("ctx:hs_min", "ctx:since_hs_min"),
  position_groups = "pos:all")
ZERO <- c("speed", "accel", "turn", "level_speed", "velocity", "speed_accel", "pair_h_close", "pair_s_close")
SWAP <- c("accel", "turn", "lvl_v", "to_h_close", "to_s_close")





## ═════════════════════════════════════════════════════════════════════════════
## 02 - ONE GAME ---------------------------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

if (!is.na(GAME)) {
  source(file.path(scripts, "R", "seq_transformer.R"))
  torch_set_num_threads(as.integer(arg("threads", "4")))
  g <- as.integer(GAME)
  RW <- readRDS(file.path(ep_dir, "rows.rds"))
  SQ <- readRDS(file.path(ep_dir, "sequences_pairs_trailing.rds"))
  POSE <- readRDS(file.path(ep_dir, "positions.rds"))
  stopifnot(identical(SQ$screen_ids, RW$P$id), identical(SQ$motion, "trailing"), identical(POSE$screen_ids, RW$P$id))
  o <- readRDS(file.path(tf_dir, sprintf("seqheads_%d.rds", g)))
  stopifnot(identical(o$episodes$data$motion, "trailing"), o$k_steps == 9L, SQ$step == 5L)
  e <- o$episodes
  X <- RW$X
  rows <- e$rows[X$eligible[e$rows]]
  base_prob <- e$prob[match(rows, e$rows), ]
  nets <- lapply(file.path(tf_dir, basename(o$nets)), torch_load)
  for (n in nets) n$eval()
  NS <- dim(SQ$base)[1]
  feats <- SQ$feats
  fi <- function(f) match(f, feats)
  H <- seq_history(matrix(SQ$base, nrow = NS * dim(SQ$base)[2]), NS, X$idx[rows], X$off[rows], o$k_steps, SQ$base_offs,
                   SQ$step, feats, SQ$flip)                          # [rows, 10, 9 moments, 30]
  C <- SQ$ctx[rows, , drop = FALSE]
  pa <- POSE$pos[[as.character(g)]]
  S <- do.call(cbind, lapply(1:4, function(s) pa[X$idx[rows], s, , drop = TRUE]))
  n <- length(rows)
  pres <- H[, , , fi("present")] == 1
  DT <- SQ$step / FPS

  predict_all <- function(h, ctx, sw) {
    do.call(rbind, lapply(split(seq_len(n), ceiling(seq_len(n) / 2000)), function(r) {
      xt <- standardise_history(h[r, , , , drop = FALSE], o$norm)
      ct <- torch_tensor(scale(ctx[r, , drop = FALSE], o$norm$cmu, o$norm$csd))
      st <- torch_tensor(sw[r, , drop = FALSE])
      Reduce(`+`, lapply(nets, function(m) as_array(with_no_grad(joint_logp(m(xt, ct, st))$exp())))) / length(nets)
    }))
  }
  CALLS <- readRDS(file.path(ep_dir, "predictions.rds"))$calls
  y <- match(X$call[rows], CALLS)
  stopifnot(!anyNA(y))
  joint_loss <- function(p) -log(pmax(p[cbind(seq_len(n), y)], 1e-12))

  # The unchanged rerun must reproduce the saved held-out probabilities.
  t0 <- Sys.time()
  p0 <- predict_all(H, C, S)
  rerun_diff <- max(abs(p0 - base_prob))
  cat(sprintf("game %d: %d eligible rows, rerun difference %.2e, one pass %.1f s\n", g, n, rerun_diff,
              as.numeric(difftime(Sys.time(), t0, units = "secs"))))
  stopifnot(rerun_diff < 1e-5)
  L <- list(base = joint_loss(p0))

  # One change applied to copies of the inputs. `perm` shuffles rows. History channels keep 0 where a player is
  # missing at that moment.
  apply_change <- function(targets, how, perm = NULL) {
    h <- H
    ctx <- C
    sw <- S
    hf <- targets[!grepl(":", targets)]
    cf <- sub("^ctx:", "", grep("^ctx:", targets, value = TRUE))
    if (length(hf)) {
      for (f in hf) {
        k <- fi(f)
        v <- if (how == "zero") array(0, dim(h)[1:3]) else H[perm, , , k]
        if (!f %in% PAIR_FEATS) v[!pres] <- 0
        h[, , , k] <- v
      }
    }
    if (length(cf)) ctx[, cf] <- if (how == "zero") 0 else C[perm, cf, drop = FALSE]
    if ("pos:all" %in% targets) sw <- S[perm, , drop = FALSE]
    list(h = h, ctx = ctx, sw = sw)
  }
  set.seed(5100 + g %% 1000)
  for (nm in names(SCRAMBLE)) {
    ls <- vapply(seq_len(REPEATS), function(k) {
      ch <- apply_change(SCRAMBLE[[nm]], "scramble", sample(n))
      joint_loss(predict_all(ch$h, ch$ctx, ch$sw))
    }, numeric(n))
    L[[paste0("scramble:", nm)]] <- rowMeans(ls)
  }
  for (nm in ZERO) {
    ch <- apply_change(SCRAMBLE[[nm]], "zero")
    L[[paste0("zero:", nm)]] <- joint_loss(predict_all(ch$h, ch$ctx, ch$sw))
  }

  # Swaps: the rate worked out from the history one moment apart (moment 1 is now, moment k + 1 is 0.2 s before k).
  K <- dim(H)[3]
  now <- 1:(K - 1L)
  prev <- 2:K
  agree <- list()
  for (f in SWAP) {
    h <- H
    k <- fi(f)
    if (f == "accel") {
      sp <- H[, , , fi("speed")]
      v <- (sp[, , now] - sp[, , prev]) / DT
      v <- pmin(MAX_ACCEL, pmax(-MAX_ACCEL, v))
      ok <- pres[, , now] & pres[, , prev]
    } else if (f == "turn") {
      vx <- H[, , , fi("vx")]
      vy <- H[, , , fi("vy")]
      sp <- H[, , , fi("speed")]
      cs <- (vx[, , now] * vx[, , prev] + vy[, , now] * vy[, , prev]) / pmax(sp[, , now] * sp[, , prev], 1e-6)
      v <- acos(pmin(1, pmax(-1, cs))) * 180 / pi
      ok <- pres[, , now] & pres[, , prev]
      v[sp[, , now] < 1 | sp[, , prev] < 1] <- 0
    } else if (f == "lvl_v") {
      lv <- H[, , , fi("lvl")]
      v <- (lv[, , now] - lv[, , prev]) / DT
      ok <- pres[, , now] & pres[, , prev]
    } else {
      who <- sub("_close$", "", f)
      d <- H[, , , fi(paste0(who, "_d"))]
      okp <- H[, , , fi(paste0(who, "_ok"))] == 1
      v <- (d[, , prev] - d[, , now]) / DT
      ok <- okp[, , now] & okp[, , prev]
    }
    v[!ok] <- 0
    old <- H[, , now, k]
    keep <- ok & (if (f %in% PAIR_FEATS) H[, , now, fi(paste0(sub("_close$", "", f), "_ok"))] == 1 else pres[, , now])
    agree[[f]] <- data.table(game_id = g, input = f, values = sum(keep), corr = cor(old[keep], v[keep]),
                             mean_abs_diff = mean(abs(old[keep] - v[keep])), sd_input = sd(old[keep]))
    h[, , now, k] <- v
    L[[paste0("swap:", f)]] <- joint_loss(predict_all(h, C, S))
  }

  saveRDS(list(game_id = g, rows = rows, loss = as.data.table(L), rerun_diff = rerun_diff, repeats = REPEATS,
               agree = rbindlist(agree), made = format(Sys.time())),
          file.path(loss_dir, sprintf("losses_%d.rds", g)))
  cat(sprintf("game %d done · %d changes\n", g, length(L) - 1L))
  quit(save = "no")
}





## ═════════════════════════════════════════════════════════════════════════════
## 03 - SUMMARY ----------------------------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

RW <- readRDS(file.path(ep_dir, "rows.rds"))
X <- RW$X
GAMES <- sort(unique(X$game_id))
files <- file.path(loss_dir, sprintf("losses_%d.rds", GAMES))
if (!all(file.exists(files))) stop("Missing games: ", paste(GAMES[!file.exists(files)], collapse = ", "))
R <- lapply(files, readRDS)
LS <- rbindlist(lapply(R, function(r) cbind(data.table(row = r$rows), r$loss)))
LS[, `:=`(id = X$id[row], game_id = X$game_id[row], off = X$off[row])]
CH <- setdiff(names(LS), c("row", "id", "game_id", "off", "base"))
W <- list(main = window_weight(LS$off, "main"),
          before_marker = as.numeric(LS$off %in% -25:-1),
          early = as.numeric(LS$off >= -50L & LS$off <= -25L),
          after = as.numeric(LS$off >= 13L & LS$off <= 38L))
boot_rise <- function(d, gm) {
  set.seed(1)
  gs <- tapply(d, gm, sum)
  gn <- tapply(d, gm, length)
  b <- replicate(REPS, {
    k <- sample(names(gs), length(gs), TRUE)
    sum(gs[k]) / sum(gn[k])
  })
  list(rise = mean(d), lo = unname(quantile(b, .025)), hi = unname(quantile(b, .975)),
       games_worse = sum(tapply(d, gm, mean) > 0))
}
sp <- fread(file.path(root, "screen_coverage", "03_outputs", "experiments_spacing", "windows.csv"))
noise <- abs(sp[model == "live_s5_8" & window == "main" & measure == "joint"]$minus_live)
imp <- rbindlist(lapply(names(W), function(wn) {
  d <- LS[W[[wn]] > 0]
  d[, wt := W[[wn]][W[[wn]] > 0]]
  rbindlist(lapply(CH, function(ch) {
    v <- d[, .(game_id = game_id[1], v = sum(get(ch) * wt) / sum(wt), b = sum(base * wt) / sum(wt)), by = id]
    r <- boot_rise(v$v - v$b, v$game_id)
    data.table(change = sub(":.*", "", ch), input = sub("^[^:]*:", "", ch), window = wn, screens = nrow(v),
               base_loss = mean(v$b), changed_loss = mean(v$v), rise = r$rise, lo = r$lo, hi = r$hi,
               games_worse = r$games_worse, start_noise = noise)
  }))
}))
imp[, matters := lo > 0 & rise > start_noise]
num <- c("base_loss", "changed_loss", "rise", "lo", "hi", "start_noise")
imp[, (num) := lapply(.SD, round, 4), .SDcols = num]
setorder(imp, window, change, -rise)
ag <- rbindlist(lapply(R, `[[`, "agree"))
ag <- ag[, .(values = sum(values), corr = weighted.mean(corr, values), mean_abs_diff = weighted.mean(mean_abs_diff, values),
             sd_input = weighted.mean(sd_input, values)), by = input]
rc <- data.table(game_id = GAMES, rerun_diff = vapply(R, `[[`, 0, "rerun_diff"), repeats = vapply(R, `[[`, 0L, "repeats"))
fwrite(imp, file.path(out_dir, "importance.csv"))
fwrite(ag, file.path(out_dir, "swap_agreement.csv"))
fwrite(rc, file.path(out_dir, "rerun_check.csv"))
print(imp[window == "main", .(change, input, rise, lo, hi, games_worse, matters)])
print(ag)
print(rc)
cat("\nWrote", out_dir, "\n")
