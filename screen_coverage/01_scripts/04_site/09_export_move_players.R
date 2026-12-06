## ═════════════════════════════════════════════════════════════════════════════
# Screen coverage, 04_site/09: the live model for the play viewer's Move Players switch (owner, 2026-12-06).
#   Rscript screen_coverage/01_scripts/04_site/09_export_move_players.R
#
# The Screen Coverage Prediction card has a Move Players switch.
# With it on, the four screen players can be dragged on the court and the card shows the live model's prediction
#   for the moved players, computed in the browser (web/src/lib/coverageModel.ts).
# A dragged player keeps his offset at every frame, so his path keeps its shape from the new spot.
# This writes what the browser needs, one file per game (web/public/data/coverage_model_<game>.json):
#   nets       the four networks trained without that game (02_cache/tf/), every weight as little-endian float32
#   norm       the input means and spreads, the masked channels and the mirrored channels
#   screens    each five-coverage screen of the game: its ten players, the switch part's position groups,
#                the ten players' positions from -4 s to +2 s around the pick frame (pos_past, 0.01 ft as int16),
#                the clock and in-game tendency inputs at every prediction frame,
#                and the live model's saved forecast at every eligible frame (the browser's parity check)
# The positions are the ones the live inputs were built from (01_inputs/09_trailing_motion.R).
# Section 02 rebuilds the live history cache from them with the pipeline's own functions and stops on any difference.
# The contact memory and closeness are rebuilt from them too, so the browser can recompute both for moved players.
## ═════════════════════════════════════════════════════════════════════════════

# Repository root, three folders above this script
source_root <- function() {
  args <- commandArgs(FALSE)
  script <- sub("^--file=", "", grep("^--file=", args, value = TRUE))
  normalizePath(file.path(dirname(normalizePath(script)), "..", "..", ".."), winslash = "/")
}
root <- source_root()

# Packages and helpers
suppressPackageStartupMessages(library(data.table))
scripts <- file.path(root, "screen_coverage", "01_scripts")
source(file.path(scripts, "R", "predictions.R"))
source(file.path(scripts, "R", "past_only.R"))
source(file.path(scripts, "R", "pair_geometry.R"))
source(file.path(scripts, "R", "screen_spot.R"))
source(file.path(scripts, "R", "episode_eligibility.R"))
source(file.path(scripts, "R", "seq_transformer.R"))

# Folders, the live cache and the file version
cache_dir <- file.path(root, "screen_coverage", "02_cache")
ep_dir <- file.path(cache_dir, "episodes_v2")
tf_dir <- file.path(cache_dir, "tf")
data_dir <- file.path(root, "web", "public", "data")
CACHE <- "sequences_pairs_trailing_spot.rds"
SCHEMA <- 1L
OFFS <- DOMAIN_START:WINDOW_END
TOL <- 1e-9





## ═════════════════════════════════════════════════════════════════════════════
## 01 - THE LIVE INPUTS --------------------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

RW <- readRDS(file.path(ep_dir, "rows.rds"))
SQ <- readRDS(file.path(ep_dir, CACHE))
POSE <- readRDS(file.path(ep_dir, "positions.rds"))
P <- RW$P
X <- RW$X
NS <- nrow(P)
games <- sort(unique(P$game_id))
stopifnot(identical(SQ$screen_ids, P$id), identical(POSE$screen_ids, P$id), identical(SQ$rules, PAST_ONLY_RULES))

# The live fold files share one set of inputs: check them once against the cache
o1 <- readRDS(file.path(tf_dir, sprintf("seqheads_%d.rds", games[1])))
D <- o1$episodes$data
stopifnot(identical(D$cache, CACHE), identical(o1$blend$tau_ft, BLEND_TAU), o1$k_steps == 5L, D$spacing == 5L,
          identical(D$mirror, "now"), identical(o1$tendencies$version, SO_FAR_PRIOR_VERSION),
          all(o1$norm$feats %in% SQ$feats), identical(names(o1$norm$cmu), D$ctx_cols))

# The live context, with the in-game tendencies from earlier possessions in place of the cached game-long ones
TP <- readRDS(file.path(ep_dir, "tendencies_prior.rds"))
stopifnot(identical(TP$version, SO_FAR_PRIOR_VERSION), identical(TP$keys, X[, paste(id, off)]))
CTX <- SQ$ctx
CTX[, colnames(TP$lsf)] <- TP$lsf
CTX <- CTX[, D$ctx_cols, drop = FALSE]
rm(TP)





## ═════════════════════════════════════════════════════════════════════════════
## 02 - POSITIONS, CHECKED AGAINST THE LIVE CACHE ------------------------------
## ═════════════════════════════════════════════════════════════════════════════

# The ten players' positions at every stored offset and the two velocity spans before the first, game by game
BASE_OFFS <- SQ$base_offs
POS_OFFS <- (min(BASE_OFFS) - 2L * SEQ_STEP):max(BASE_OFFS)
bundle <- function(g) readRDS(file.path(root, "web", "cache", "explore", sprintf("bundle_%d.rds", g)))
PX <- PY <- array(NA_real_, c(NS, length(POS_OFFS), 10L))
for (g in games) {
  s <- which(P$game_id == g)
  pos <- ten_player_positions(bundle(g), P[s], SQ$roster[s, , drop = FALSE], POS_OFFS)
  PX[s, , ] <- pos$PX
  PY[s, , ] <- pos$PY
}

# Positions are stored to 0.01 ft, so int16 hundredths keep them exactly.
stopifnot(max(abs(PX * 100 - round(PX * 100)), na.rm = TRUE) < 1e-6, max(abs(c(PX, PY)), na.rm = TRUE) < 320)

# The live history cache rebuilt from these positions with the pipeline's own functions
base <- sequence_base(PX, PY, POS_OFFS, BASE_OFFS, SEQ_STEP, motion = "trailing")
nb <- dim(base)
base <- array(c(base, pair_channels(base, TRAIL_VLAG)), c(nb[1:3], nb[4] + length(PAIR_FEATS)),
              dimnames = list(NULL, NULL, NULL, c(dimnames(base)[[4]], PAIR_FEATS)))
base <- spot_channels(base, BASE_OFFS, TRAIL_VLAG)$base
stopifnot(identical(dimnames(base)[[4]], SQ$feats))
d_base <- max(abs(base - SQ$base))
cat(sprintf("Live history cache rebuilt from the exported positions, largest difference %.2e\n", d_base))
stopifnot(d_base < TOL)
rm(base)

# Closeness and the contact memory rebuilt from the same positions on the eligible rows
ev <- which(X$eligible)
k_at <- match(X$off[ev], POS_OFFS)
d_hs <- sqrt((PX[cbind(X$idx[ev], k_at, 1L)] - PX[cbind(X$idx[ev], k_at, 2L)])^2 +
             (PY[cbind(X$idx[ev], k_at, 1L)] - PY[cbind(X$idx[ev], k_at, 2L)])^2)
mem <- contact_memory(PX, PY, X$idx[ev], X$off[ev], POS_OFFS)
d_ctx <- c(closeness = max(abs(1 / (1 + d_hs / 5) - CTX[ev, "closeness"])),
           hs_min = max(abs(mem[, 1] - CTX[ev, "hs_min"])), since_hs_min = max(abs(mem[, 2] - CTX[ev, "since_hs_min"])))
print(signif(d_ctx, 3))
stopifnot(!anyNA(mem), all(d_ctx < TOL))





## ═════════════════════════════════════════════════════════════════════════════
## 03 - ONE FILE PER GAME ------------------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

# Little-endian bytes as base64: float32 for weights and inputs (NaN where missing), int16 hundredths for positions
# (-32768 where missing).
b64_f32 <- function(v) jsonlite::base64_enc(writeBin(as.numeric(v), raw(), size = 4L, endian = "little"))
b64_i16 <- function(v) {
  v <- round(as.numeric(v) * 100)
  v[is.na(v)] <- -32768
  jsonlite::base64_enc(writeBin(as.integer(v), raw(), size = 2L, endian = "little"))
}

#' Every weight of a network by its torch name, with its shape.
#' A matrix is written row by row (row-major), so weight[out, in] reads as out rows of `in` numbers.
net_weights <- function(net) {
  lapply(net$parameters, function(p) {
    a <- as_array(p$detach())
    v <- if (is.matrix(a)) as.vector(t(a)) else as.vector(a)
    list(shape = dim(p), data = b64_f32(v))
  })
}

# Rows of each screen by offset, and the context and saved forecast columns
xrow <- split(seq_len(nrow(X)), X$idx)
SW <- c("p_guard", "p_wing", "p_big")
stopifnot(identical(POSE$cols, SW))

for (g in games) {
  # The fold's networks, settings and saved forecasts on its episode rows
  o <- readRDS(file.path(tf_dir, sprintf("seqheads_%d.rds", g)))
  e <- o$episodes
  stopifnot(identical(e$screen_ids, P$id), identical(o$norm$feats, o1$norm$feats), identical(o$personnel$sw_cols, o1$personnel$sw_cols))
  nets <- lapply(file.path(tf_dir, basename(o$nets)), torch_load)
  for (n in nets) {
    n$eval()
    stopifnot(identical(n$order, "time_first"), isTRUE(n$split), !isTRUE(n$dep_show), n$n_sw == 12L, n$steps == 5L)
  }
  prob <- matrix(NA_real_, nrow(X), length(RW$calls))
  prob[e$rows, ] <- e$prob
  pa <- POSE$pos[[as.character(g)]]

  # One entry per screen of the game
  screens <- lapply(which(P$game_id == g), function(k) {
    r <- xrow[[as.character(k)]]
    at <- match(OFFS, X$off[r])
    elig <- !is.na(at) & X$eligible[r[pmax(at, 1L)]]
    # Context inputs the drag leaves alone (clock and in-game tendencies), and the saved forecast, offset by offset
    cx <- matrix(NA_real_, length(OFFS), 6L)
    cx[!is.na(at), ] <- CTX[r[at[!is.na(at)]], 1:6]
    pr <- matrix(NA_real_, length(OFFS), length(RW$calls))
    pr[elig, ] <- prob[r[at[elig]], ]
    stopifnot(!anyNA(pr[elig, ]), !anyNA(cx[elig, ]))
    list(id = P$id[k], f0 = P$f0[k], roster = SQ$roster[k, ],
         sw = as.vector(t(pa[k, 1:4, ])),
         px = b64_i16(t(PX[k, , ])), py = b64_i16(t(PY[k, , ])),
         ctx = b64_f32(t(cx)), prob = b64_f32(t(pr)))
  })

  # Write the game's file
  out <- list(schema_version = SCHEMA, release = LIVE_RELEASE, model = SEQ_MODEL, game = g, fps = FPS,
              hoop_x = HOOP_X, calls = RW$calls, offsets = range(OFFS), pos_offsets = range(POS_OFFS),
              base_offsets = range(BASE_OFFS), k_steps = o$k_steps, spacing = D$spacing, vlag = TRAIL_VLAG,
              alag = TRAIL_ALAG, max_speed = TRAIL_MAX_SPEED, max_accel = TRAIL_MAX_ACCEL, hold_cap = SEQ_HOLD_CAP,
              dead = SEQ_DEAD, memory_window = 50L, blend_tau = BLEND_TAU, roles = ROLE_OF_ROW,
              feats = o$norm$feats, flip = intersect(SQ$flip, o$norm$feats), masked = as.list(o$norm$masked),
              ctx_cols = D$ctx_cols, sw_cols = o$personnel$sw_cols,
              norm = list(mu = o$norm$mu, sdv = o$norm$sdv, cmu = unname(o$norm$cmu), csd = unname(o$norm$csd)),
              nets = lapply(nets, net_weights), screens = screens,
              generated = format(Sys.time(), "%Y-%m-%d %H:%M"))
  path <- file.path(data_dir, sprintf("coverage_model_%d.json", g))
  jsonlite::write_json(out, path, auto_unbox = TRUE, digits = NA)
  cat(sprintf("Wrote coverage_model_%d.json · %d screens · %.1f MB\n", g, length(screens), file.size(path) / 1e6))
}
