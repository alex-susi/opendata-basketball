## ═════════════════════════════════════════════════════════════════════════════
# Screen coverage, 02_models/04: blend a run's networks over both court orientations and write live-format fold files
#   (owner, 2026-12-05).
#   Rscript screen_coverage/01_scripts/02_models/04_blend_run.R --run=<run> --out=<dir> [--live]
#   Rscript screen_coverage/01_scripts/02_models/04_blend_run.R --repro=<release>/tf
#
# The live model reads every play as turned for the attack and as mirrored, and blends the two within 1 ft of the middle
#   (BLEND_TAU, 03_evaluation/06_orientation_blend.R).
# zz_Archive/61_promote_short.R did this for the networks it promoted.
# This step does the same for any run in 02_cache/experiments/coverage_product/<run>/ trained on the episode rows with
#   02_models/02_train_transformer.R, so models compared on the pages are all blended the same way.
# It reads each run's own inputs: its history length (one moment for --history=none), its player and context columns,
#   and the in-game tendencies it was trained with
#   (--tendencies=prior swaps in 01_inputs/11_prior_tendencies.R's shares).
#
# For every fold it first checks that choosing the mirror rule's side reproduces the run's saved forecasts,
#   then writes seqheads_<game>.rds into <dir> in the live layout: forecasts on the rows of logistic_per_frame.rds
#   (the 1,463 graded screens), with every episode row's blended forecast, heads,
#   attention and validation forecast in $episodes.
# Networks are copied beside them. --live is needed to write into 02_cache/tf (02_models/05_promote_prior.R).
#
# --repro=<dir> reruns the blend from blended fold files and their networks
#   (a frozen release's tf/) on every episode row and stops if any forecast differs from the saved one
#   (02_models/05_promote_prior.R), writing the check to --repro-csv=<file>.
#
# Writes <dir>/seqheads_<game>.rds and seqheads_<game>_seed<k>.pt, and <dir>/blend_checks.csv.
## ═════════════════════════════════════════════════════════════════════════════

# Repository root, three folders above this script
source_root <- function() {
  args <- commandArgs(FALSE)
  script <- sub("^--file=", "", grep("^--file=", args, value = TRUE))
  normalizePath(file.path(dirname(normalizePath(script)), "..", "..", ".."), winslash = "/")
}
root <- source_root()

# Packages and helpers, with eight torch threads
suppressPackageStartupMessages(library(data.table))
scripts <- file.path(root, "screen_coverage", "01_scripts")
source(file.path(scripts, "R", "predictions.R"))
source(file.path(scripts, "R", "past_only.R"))
source(file.path(scripts, "R", "seq_transformer.R"))
torch_set_num_threads(8L)

# Cache folder and a reader for --name=value options
cache_dir <- file.path(root, "screen_coverage", "02_cache")
ep_dir <- file.path(cache_dir, "episodes_v2")
arg <- function(name, default = NA_character_) {
  hit <- grep(paste0("^--", name, "="), commandArgs(TRUE), value = TRUE)
  if (length(hit)) sub(paste0("^--", name, "="), "", hit[1]) else default
}

# The run to blend, the output folder, or --repro to rerun a blended folder
RUN <- arg("run")
OUT <- arg("out")
REPRO <- arg("repro")
abs_path <- function(p) if (grepl("^([A-Za-z]:)?[/\\\\]", p)) p else file.path(root, p)
if (!is.na(REPRO)) {
  src_dir <- abs_path(REPRO)
  RUN <- basename(dirname(src_dir))
  OUT <- file.path(tempdir(), "unused")
}

# Source folder, and a guard against writing into the live folder
if (is.na(RUN) || is.na(OUT)) stop("Pass --run=<run> and --out=<dir>, or --repro=<dir>")
if (is.na(REPRO)) src_dir <- file.path(cache_dir, "experiments", "coverage_product", RUN)
out_dir <- abs_path(OUT)
live_tf <- normalizePath(file.path(cache_dir, "tf"), winslash = "/", mustWork = FALSE)
if (normalizePath(out_dir, winslash = "/", mustWork = FALSE) == live_tf && !"--live" %in% commandArgs(TRUE)) {
  stop("Writing into 02_cache/tf needs --live (02_models/05_promote_prior.R)")
}
dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)
TOL <- 1e-6





## ═════════════════════════════════════════════════════════════════════════════
## 01 - INPUTS -----------------------------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

L <- readRDS(file.path(cache_dir, "logistic_per_frame.rds"))
RW <- readRDS(file.path(ep_dir, "rows.rds"))
POSE <- readRDS(file.path(ep_dir, "positions.rds"))
games <- sort(unique(L$X$game_id))
# --only=<game>: blend one fold (a check while the other folds train).
# The fold loop then covers that game only.
if (!is.na(arg("only"))) games <- as.integer(arg("only"))
o1 <- readRDS(file.path(src_dir, sprintf("seqheads_%d.rds", games[1])))
# A blended fold file keeps the run's own settings with its episode rows.
if (!is.na(REPRO)) o1$data <- o1$episodes$data
stopifnot(identical(o1$data$name, "episodes_v2"), !is.null(o1$data$cache))
SQ <- readRDS(file.path(ep_dir, o1$data$cache))
stopifnot(identical(SQ$screen_ids, RW$P$id), identical(SQ$rules, PAST_ONLY_RULES), identical(RW$rules, PAST_ONLY_RULES))
# The run's tendencies: the cached game-long shares, or those from earlier possessions only.
if (!is.null(o1$data$tendencies)) {
  TP <- readRDS(file.path(ep_dir, "tendencies_prior.rds"))
  stopifnot(identical(TP$version, o1$data$tendencies$version), identical(TP$keys, RW$X[, paste(id, off)]))
  SQ$ctx[, colnames(TP$lsf)] <- TP$lsf
  rm(TP)
}

# Context, rows and histories as one flat matrix
CTX <- SQ$ctx[, o1$data$ctx_cols, drop = FALSE]
X <- RW$X
NS <- dim(SQ$base)[1]
flat <- matrix(SQ$base, nrow = NS * dim(SQ$base)[2])

# Screener's y column and the row keys of the two row tables
yi <- match("y", SQ$feats)
key_L <- L$X[, paste(id, off)]
key_E <- X[, paste(id, off)]
cat(sprintf("Run %s · %d moments · %d player inputs · context %s · tendencies %s\n", RUN, o1$k_steps,
            length(o1$norm$feats), paste(colnames(CTX), collapse = " "),
            if (is.null(o1$data$tendencies)) "whole game" else "earlier possessions only"))





## ═════════════════════════════════════════════════════════════════════════════
## 02 - BOTH ORIENTATIONS AND THE BLEND ----------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

#' Joint probabilities, head probabilities and screen-four attention for rows r of fold file o, read as turned
#'   (no mirroring) and mirrored, each averaged over the networks (as zz_Archive/61_promote_short.R).
both_sides <- function(o, nets, r, g) {
  # Inputs this run uses and the ones that flip in the mirror
  keep <- match(o$norm$feats, SQ$feats)
  stopifnot(!anyNA(keep), identical(colnames(CTX), names(o$norm$cmu)))
  fk <- match(intersect(SQ$flip, o$norm$feats), o$norm$feats)
  pa <- POSE$pos[[as.character(g)]]

  # One side for rows rr: build histories, mirror if asked, average the networks
  one <- function(rr, mirror) {
    h <- seq_history(flat, NS, X$idx[rr], X$off[rr], o$k_steps, SQ$base_offs, o$data$spacing, SQ$feats, character(0))[, , , keep, drop = FALSE]
    if (mirror) for (f in fk) h[, , , f] <- -h[, , , f]
    xt <- standardise_history(h, o$norm)
    ct <- torch_tensor(scale(CTX[rr, , drop = FALSE], o$norm$cmu, o$norm$csd))
    sw <- torch_tensor(do.call(cbind, lapply(1:4, function(s) pa[X$idx[rr], s, , drop = TRUE])))
    per <- lapply(nets, function(n) {
      out <- with_no_grad(n(xt, ct, sw, return_attention = TRUE))
      w <- as_array(out$attention[[length(out$attention)]])
      list(prob = as_array(joint_logp(out$logits)$exp()), heads = as_array(torch_sigmoid(out$logits)),
           att = apply(w[, , 1:4, , drop = FALSE], c(1, 4), mean))
    })
    lapply(setNames(nm = c("prob", "heads", "att")), function(k) Reduce(`+`, lapply(per, `[[`, k)) / length(per))
  }

  # Both sides 2,000 rows at a time, and the screener's y
  chunks <- split(r, ceiling(seq_along(r) / 2000))
  side <- function(mirror) {
    parts <- lapply(chunks, one, mirror = mirror)
    lapply(setNames(nm = c("prob", "heads", "att")), function(k) do.call(rbind, lapply(parts, `[[`, k)))
  }
  list(turned = side(FALSE), mirrored = side(TRUE),
       scr_y = SQ$base[cbind(X$idx[r], match(X$off[r], SQ$base_offs), 2L, yi)])
}
#' The blend of both sides, or (pick = TRUE) the side the mirror rule picks, for checking against saved forecasts.
combine <- function(b, pick = FALSE) {
  w <- if (pick) as.numeric(b$scr_y >= 0) else orientation_weight(b$scr_y)
  lapply(setNames(nm = c("prob", "heads", "att")), function(k) b$turned[[k]] * w + b$mirrored[[k]] * (1 - w))
}





## ═════════════════════════════════════════════════════════════════════════════
## 03 - RERUN A FROZEN COPY (--repro) ------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

# Every episode row of every blended fold file, rerun from its own networks and compared with the saved forecasts.
if (!is.na(REPRO)) {
  repro <- rbindlist(lapply(games, function(g) {
    # This fold's networks and saved episode forecasts
    o <- readRDS(file.path(src_dir, sprintf("seqheads_%d.rds", g)))
    e <- o$episodes
    o$data <- e$data
    nets <- lapply(file.path(src_dir, basename(o$nets)), torch_load)
    for (n in nets) n$eval()

    # Rerun and compare
    pr <- combine(both_sides(o, nets, e$rows, g))$prob
    d <- abs(pr - e$prob)
    ds <- max(abs(o$prob - e$prob[match(key_L[o$rows], key_E[e$rows]), ]))
    cat(sprintf("fold %d: %d episode rows, largest rerun difference %.2e, site rows %.2e\n", g, nrow(d), max(d), ds))
    data.table(test_game = g, rows = nrow(d), site_rows = length(o$rows), max_abs_diff = max(d), mean_abs_diff = mean(d),
               site_rows_max_diff = ds, row_sums_ok = all(abs(rowSums(pr) - 1) < 1e-5))
  }))
  if (!is.na(arg("repro-csv"))) fwrite(repro, abs_path(arg("repro-csv")))

  # Any difference stops the script
  bad <- any(repro$max_abs_diff > TOL) || any(repro$site_rows_max_diff > 0) || !all(repro$row_sums_ok)
  if (bad) stop("Rerun probabilities differ from the saved ones")
  cat("Rerun matches in every fold\n")
  quit(save = "no", status = 0L)
}





## ═════════════════════════════════════════════════════════════════════════════
## 04 - EVERY FOLD -------------------------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

checks <- list()
for (g in games) {
  # This fold's file, checked against the run's settings
  o <- readRDS(file.path(src_dir, sprintf("seqheads_%d.rds", g)))
  p <- o$personnel
  stopifnot(identical(o$rules, PAST_ONLY_RULES), identical(o$screen_ids, RW$P$id), identical(o$data$episode_rules, RW$episode_rules),
            identical(o$data$cache, o1$data$cache), identical(o$data$ctx_cols, o1$data$ctx_cols),
            identical(o$data$tendencies, o1$data$tendencies), identical(o$data$mirror, "now"), p$pos_into == "switch")

  # Load the networks and read both sides for the test and validation rows
  nets_src <- file.path(src_dir, basename(o$nets))
  nets <- lapply(nets_src, torch_load)
  for (n in nets) n$eval()
  be <- both_sides(o, nets, o$rows, g)
  bv <- both_sides(o, nets, o$val_rows, g)

  # Choosing the mirror rule's side must give the run's saved forecasts
  pe <- combine(be, pick = TRUE)
  pv <- combine(bv, pick = TRUE)
  chk <- data.table(test_game = g, episode_rows = length(o$rows), val_rows = length(o$val_rows),
                    prob_diff = max(abs(pe$prob - o$prob)), heads_diff = max(abs(pe$heads - o$heads)),
                    att_diff = max(abs(pe$att - o$att)), val_diff = max(abs(pv$prob - o$val_prob)),
                    rows_near_middle = sum(abs(be$scr_y) < BLEND_TAU))
  checks[[length(checks) + 1]] <- chk
  if (chk$prob_diff > TOL || chk$heads_diff > TOL || chk$att_diff > TOL || chk$val_diff > TOL) {
    print(chk)
    stop("Choosing the mirror rule's side does not give the run's saved forecasts in fold ", g)
  }

  # Blended forecasts, and the networks copied to the output folder
  ne <- combine(be)
  nv <- combine(bv)
  nets_to <- file.path(out_dir, sprintf("seqheads_%d_seed%d.pt", g, o$best$seed))
  stopifnot(all(file.copy(nets_src, nets_to, overwrite = TRUE)))
  # The held-out rows of logistic_per_frame.rds for this game, in its order,
  #   matched to the run's rows by screen and frame.
  rows <- which(L$X$game_id == g)
  m <- match(key_L[rows], key_E[o$rows])
  stopifnot(!anyNA(m))
  vk <- match(key_E[o$val_rows], key_L)

  # How the blend was made, saved with the fold
  blend <- list(tau_ft = BLEND_TAU, weight = "0.5 + y / (2 tau) on the as-turned read, held in [0, 1]",
                y = "the screener's own y at the prediction frame", chosen_by = "55_orientation_blend.R",
                unblended_folds = src_dir, script = "64_blend_run.R")

  # The fold file in the site's layout, with the episode rows alongside
  saved <- list(variant = "seqheads", test_game = g, val_game = o$val_game, rows = rows, prob = ne$prob[m, , drop = FALSE],
                heads = ne$heads[m, , drop = FALSE], att = ne$att[m, , drop = FALSE], curves = o$curves, best = o$best,
                seconds = o$seconds, nets = nets_to, norm = o$norm, k_steps = o$k_steps, rules = PAST_ONLY_RULES,
                screen_ids = L$P$id, stopping = o$stopping, val_rows = vk[!is.na(vk)],
                val_prob = nv$prob[!is.na(vk), , drop = FALSE], promoted_from = src_dir, personnel = p,
                switch_part = list(inputs = p$sw_cols, positions = "hard", source = "28_fold_positions.R"), blend = blend,
                tendencies = o$data$tendencies,
                episodes = list(rows = o$rows, prob = ne$prob, heads = ne$heads, att = ne$att, val_rows = o$val_rows,
                                val_prob = nv$prob, screen_ids = o$screen_ids, data = o$data,
                                inputs = paste0("02_cache/episodes_v2/ (rows.rds, ", o$data$cache, ", positions.rds",
                                                if (!is.null(o$data$tendencies)) ", tendencies_prior.rds", ")")))
  stopifnot(all(abs(rowSums(saved$episodes$prob) - 1) < 1e-5))
  saveRDS(saved, file.path(out_dir, sprintf("seqheads_%d.rds", g)))
  cat(sprintf("fold %d blended · best epochs %s · %d graded rows · %d episode rows (%d within %g ft of the middle)\n",
              g, paste(o$best$epoch, collapse = "/"), length(rows), length(o$rows), chk$rows_near_middle, BLEND_TAU))
}

# Save the checks
checks <- rbindlist(checks)
fwrite(checks, file.path(out_dir, "blend_checks.csv"))
cat("Wrote", out_dir, "\n")
