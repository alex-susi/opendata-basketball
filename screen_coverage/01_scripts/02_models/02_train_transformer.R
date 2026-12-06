## ═════════════════════════════════════════════════════════════════════════════
# Screen coverage, 02_models/02: train the live time-aware, two-head transformer, leave-one-game-out.
#   Rscript screen_coverage/01_scripts/02_models/02_train_transformer.R --fold=<gameId> [--force]
#
# Needs 01_inputs/01_logistic_baseline.R and 01_inputs/02_build_sequences.R.
# It has no input for when the screen comes.
# Its inputs are each player's last 1.6 s (nine steps, R/seq_transformer.R) and the screen-level context (time to act,
#   the defense's earlier calls, closeness, and the memory of contact:
#   the closest the handler has been to the screener over the last 2 s, and how long ago).
#
# Training: the next game in order is the validation game, eight games train;
#   each epoch draws 3 random prediction frames per training screen, evenly across -2 s to +1 s;
#   early stopping on the validation game's log loss weighted by the fixed "main" time curve (R/window_weights.R:
#   full weight from -0.9 s to +0.24 s around the pick frame, ramps to zero at -1.8 s and +0.5 s),
#   on its every third frame with weight > 0; four random starts averaged (each seeded on its own,
#   so separate runs of starts 1-2 and 3-4 average to the same model).
# Since 2026-11-15; before that the stopping score counted every third frame from -2 s to +1 s equally and two starts
#   were averaged (snapshot 02_cache/v2_flat_2026-11-12/).
# Standardisation uses the training screens only.
# Each player's history is mirrored with the prediction frame so that the screener is on the y >= 0 side then.
# The validation game's predictions at every frame are saved with the test game's.
#
# Writes screen_coverage/02_cache/tf/seqheads_<gameId>.rds: for the test game's rows
#   (in the row order of logistic_per_frame.rds) the five joint-call probabilities, the three head probabilities
#   (switch, under | not switch, show | not switch), the four screen rows' attention across players (last layer,
#   heads averaged), the training curves, the standardisation, and the rules the inputs were built under;
#   and the trained networks, tf/seqheads_<gameId>_seed<k>.pt,
#   so that zz_Archive/05_test_past_only.R can rerun a prediction from changed inputs.
# Since 2026-11-12 the inputs are past-only (R/past_only.R) and the defense's calls so far use an even-split prior.
#
# Lane experiment (2026-11-15): --variant=A|B|C [--seeds=1,2] trains on
#   screen_coverage/02_cache/experiments/lanes/<variant>/sequences.rds
#   (01_inputs/02_build_sequences.R --variant) and writes to that folder's tf_s<seeds>/.
# The roll-lane distance and closing speed are standardised with the valid training entries only and set to 0
#   (in standardised space) wherever their flag is 0.
# Without --variant nothing changes.
#
# Timing experiment (2026-11-15): --timing=none|physics|learned [--seeds=1,2] trains under the fixed time weights
#   (R/window_weights.R, curve "main"): early stopping on the main-curve weighted log loss of the validation game
#   (its every third frame with weight > 0), and the validation game's predictions at every frame are saved with the
#   test game's. physics / learned add the step-1 time-to-screen inputs of zz_Archive/17_time_to_screen.R for this fold
#   to the context (physics: screener time to stop, handler-screener time to meet, and their flags; learned:
#   the median estimate and its 10-90% spread); none adds nothing
#   (the current model's settings under the new stopping rule).
# Writes to screen_coverage/02_cache/experiments/timing/<timing>/tf_s<seeds>/.
# With --extra=hoop_speed (2026-11-15) each player also gets his speed toward or away from the hoop as a movement
#   channel; files go to <timing>+hoop_speed/.
#
# Personnel experiment (2026-11-19): --personnel [--seeds=1,2] trains the live model's settings plus the inputs of
#   01_inputs/06_build_personnel.R: each player's guard / wing / big probability as three movement channels
#   (from this fold's positions, 01_inputs/05_fold_positions.R, fitted without the test game;
#   0 when the player is absent; not mirrored) and the possession's memory (earlier switch, earlier pick,
#   cross-match) as three context columns.
# Writes to screen_coverage/02_cache/experiments/personnel/tf_s<seeds>/.
# With --positions=hard (owner, 2026-11-19) each player's channels are his most likely group as 0/1 indicators instead
#   of the three probabilities; files go to personnel_hard/.
# With --positions=none (owner, 2026-11-19) there are no position channels, only the memory;
#   files go to personnel_memory/.
#
# --out-dir=<folder> (2026-11-21, coverage product plan): write the fold file and networks to that folder instead
#   (relative to the repository root unless absolute), so reruns never land in the live or older experiment folders.
# Everything else is unchanged; the fold file also records the folder and the arguments it was run with.
#
# --data=episodes_v2 (2026-11-27, coverage product plan Phase 5b):
#   train on the episode rows of 01_inputs/07_episode_predictions.R (02_cache/episodes_v2/: rows.rds, sequences.rds,
#   positions.rds) instead of the old cohort.
# Training and validation use the eligible rows only (episode rules version 2, −2 s to +1.5 s,
#   stopped at the handler's pass).
# The test game is predicted on all its rows, eligible and old, so both can be scored.
# Needs --out-dir.
# Everything else (architecture, stopping on the main curve, frames per epoch, starts) is unchanged.
#
# Phase 6 experiments (2026-11-27), each with --data=episodes_v2 and one change only:
#   --dep-show              B4 · show | over and show | under in place of one show number (R/seq_transformer.R)
#   --pairs                 B2 · the 14 pair channels of R/pair_geometry.R on the two defender rows,
#                             read from 02_cache/episodes_v2/sequences_pairs.rds (01_inputs/08_coverage_experiments.R),
#                             standardised on their valid training entries and 0 where the pair is missing
#   --order=space_first     B5 · players compared at every history step first, then each player along time
#
# --motion=trailing (2026-11-28, with --data=episodes_v2 --pairs):
#   B2 with velocity over the last 0.08 s and acceleration and turn against the velocity 0.16 s earlier
#   (the site's spans, past-only, raw positions), read from 02_cache/episodes_v2/sequences_pairs_trailing.rds
#   (01_inputs/09_trailing_motion.R).
# History spacing is unchanged.
#
# --history=none (2026-11-28, with --data=episodes_v2 --pairs --motion=trailing): trailing B2 with one history step
#   (the prediction frame) and no level hold or contact memory, so its inputs are only what is known at that frame.
#
# --spacing=<frames> --moments=<n> (2026-11-28, with --data=episodes_v2 --pairs --motion=trailing):
#   trailing B2 with n history moments (counting now) every <frames> frames, in place of 9 moments 5 frames
#   (0.2 s) apart.
# Histories longer than 1.6 s read 02_cache/episodes_v2/sequences_pairs_trailing_wide.rds
#   (zz_Archive/49_wide_history_cache.R).
#
# --drop=<input,input> (2026-11-29, with --data=episodes_v2 --pairs --motion=trailing):
#   trailing B2 with the named player inputs left out of every history moment (first run · accel,turn,
#   after zz_Archive/51_input_importance.R found both covered by the speed and velocity history).
# Rows, architecture and every other input are unchanged.
#
# --mirror=both (owner, 2026-11-29, with --data=episodes_v2 --pairs --motion=trailing):
#   each history is still mirrored so the screener is on y >= 0 at the prediction frame,
#   but training flips half the rows to the other side at random, and every prediction (stopping score,
#   test and validation forecasts) averages the two sides.
# The prediction then no longer jumps on the frame the screener crosses the middle of the floor.
# Default --mirror=now is the live rule. --mirror=none (owner, 2026-11-29): no mirroring at all.
# Every history keeps the court as turned for the attack (hoop at +x),
#   so the side of the floor stays in the inputs and nothing flips when the screener crosses the middle.
#
# --level-memory (owner, 2026-11-29, with --data=episodes_v2 --pairs --motion=trailing):
#   level hold replaced by the fold's level memory from zz_Archive/54_level_memory.R.
# Rows, architecture and every other input are unchanged.
#
# --spot (owner, 2026-11-30, with --data=episodes_v2 --pairs --motion=trailing):
#   the 15 screen-set channels of 01_inputs/10_screen_spot_cache.R added to every player's history,
#   level hold frozen at the pick frame.
# SkillCorner's pick frame is taken as when the screen was set.
# Rows, architecture and every other input are unchanged.
## ═════════════════════════════════════════════════════════════════════════════

# Repository root, three folders above this script
source_root <- function() {
  args <- commandArgs(FALSE)
  script <- sub("^--file=", "", grep("^--file=", args, value = TRUE))
  normalizePath(file.path(dirname(normalizePath(script)), "..", "..", ".."), winslash = "/")
}
root <- source_root()

# Packages and helpers, with one torch thread
suppressPackageStartupMessages(library(data.table))
source(file.path(root, "screen_coverage", "01_scripts", "R", "seq_transformer.R"))
source(file.path(root, "screen_coverage", "01_scripts", "R", "past_only.R"))
torch_set_num_threads(1L)

# Reader for --name=value options
arg <- function(name, default = NULL) {
  hit <- grep(paste0("^--", name, "="), commandArgs(TRUE), value = TRUE)
  if (length(hit)) sub(paste0("^--", name, "="), "", hit[1]) else default
}

# Fold, experiment and personnel options
FOLD <- as.integer(arg("fold"))
VARIANT <- arg("variant", NA_character_)
TIMING <- arg("timing", NA_character_)
EXTRA <- arg("extra", NA_character_)
PERSONNEL <- "--personnel" %in% commandArgs(TRUE)
POS_FORM <- arg("positions", "soft")
if (!POS_FORM %in% c("soft", "hard", "none")) stop("Unknown --positions: ", POS_FORM)
# --memory=no leaves the possession's memory out (positions only);
#   --pos-players=defenders gives position channels to the two screen defenders only (roster slots 3 and 4),
#   the other eight players get zeros.
USE_MEMORY <- arg("memory", "yes") != "no"
POS_PLAYERS <- arg("pos-players", "all")
if (!POS_PLAYERS %in% c("all", "defenders")) stop("Unknown --pos-players: ", POS_PLAYERS)
# --pos-into=switch (owner, 2026-11-19): the four screen players' groups (handler, screener and their defenders,
#   3 each) go into the switch part of the head only
#   (R/seq_transformer.R, n_sw).
# Default "players": position channels on the players' rows, as in the earlier runs.
POS_INTO <- arg("pos-into", "players")
if (!POS_INTO %in% c("players", "switch")) stop("Unknown --pos-into: ", POS_INTO)
# The split-head control (owner, 2026-11-19): --positions=none --pos-into=switch --memory=no builds the same split final
#   layer with nothing added, so the split itself can be judged apart from the positions.
CONTROL <- PERSONNEL && POS_FORM == "none" && POS_INTO == "switch" && !USE_MEMORY
if (PERSONNEL && POS_FORM == "none" && !USE_MEMORY && !CONTROL) stop("--positions=none with --memory=no adds nothing")
if (POS_INTO == "switch" && POS_PLAYERS != "all") stop("--pos-into=switch uses the four screen players")
if (POS_INTO == "switch" && POS_FORM == "none" && !CONTROL) stop("--pos-into=switch with --positions=none is the control: add --memory=no")
# Live and timing runs stop on the main time curve and average four starts;
#   the closed lane experiment keeps the flat stopping score and two starts it was run with.
WEIGHTED <- is.na(VARIANT)
SEEDS <- as.integer(strsplit(arg("seeds", if (WEIGHTED) "1,2,3,4" else "1,2"), ",")[[1]])

# Time-curve weights, cache folders and the default output folder
source(file.path(root, "screen_coverage", "01_scripts", "R", "window_weights.R"))
cache_dir <- file.path(root, "screen_coverage", "02_cache")
seq_path <- file.path(cache_dir, "sequences.rds")
tf_dir <- file.path(cache_dir, "tf")

# Experiments cannot be combined, and each picks its own output folder
if (!is.na(VARIANT) && !is.na(TIMING)) stop("--variant and --timing are separate experiments")
if (PERSONNEL && (!is.na(VARIANT) || !is.na(TIMING))) stop("--personnel is a separate experiment from --variant and --timing")
if (PERSONNEL) {
  version_dir <- paste0(c(soft = "personnel", hard = "personnel_hard", none = "personnel_memory")[[POS_FORM]],
                        if (POS_PLAYERS == "defenders") "_def" else "", if (POS_INTO == "switch") "_swhead" else "",
                        if (USE_MEMORY) "" else "_nomem")
  if (CONTROL) version_dir <- "split_head_control"
  tf_dir <- file.path(cache_dir, "experiments", version_dir, paste0("tf_s", paste(range(SEEDS), collapse = "-")))
} else if (!is.na(VARIANT)) {
  source(file.path(root, "screen_coverage", "01_scripts", "R", "lane_variants.R"))
  if (!VARIANT %in% names(LANE_VARIANTS)) stop("Unknown --variant: ", VARIANT)
  seq_path <- file.path(lane_dir(root, VARIANT), "sequences.rds")
  tf_dir <- lane_tf_dir(root, VARIANT, SEEDS)
} else if (!is.na(TIMING)) {
  source(file.path(root, "screen_coverage", "01_scripts", "R", "time_to_screen.R"))
  if (!TIMING %in% c("none", "physics", "learned")) stop("Unknown --timing: ", TIMING)
  if (!is.na(EXTRA) && EXTRA != "hoop_speed") stop("Unknown --extra: ", EXTRA)
  version_dir <- if (is.na(EXTRA)) TIMING else paste(TIMING, EXTRA, sep = "+")
  tf_dir <- file.path(cache_dir, "experiments", "timing", version_dir, paste0("tf_s", paste(range(SEEDS), collapse = "-")))
} else if (!identical(SEEDS, 1:4) && !PERSONNEL) stop("--seeds is for the lane, timing and personnel experiments only")
if (!is.na(EXTRA) && is.na(TIMING)) stop("--extra is for the timing experiment only (with --timing)")

# --out-dir overrides the output folder and stops if it points at the live one
OUT_DIR <- arg("out-dir", NA_character_)
if (!is.na(OUT_DIR)) {
  tf_dir <- if (grepl("^([A-Za-z]:)?[/\\\\]", OUT_DIR)) OUT_DIR else file.path(root, OUT_DIR)
  if (normalizePath(tf_dir, winslash = "/", mustWork = FALSE) == normalizePath(file.path(cache_dir, "tf"), winslash = "/", mustWork = FALSE)) {
    stop("--out-dir must not be the live folder 02_cache/tf")
  }
}

# --data reads the episode caches, and its options
DATA <- arg("data", NA_character_)
if (!is.na(DATA) && DATA != "episodes_v2") stop("Unknown --data: ", DATA)
if (!is.na(DATA) && is.na(OUT_DIR)) stop("--data needs --out-dir")
data_dir <- if (is.na(DATA)) NA_character_ else file.path(cache_dir, DATA)
DEP_SHOW <- "--dep-show" %in% commandArgs(TRUE)
PAIRS <- "--pairs" %in% commandArgs(TRUE)
ORDER <- arg("order", "time_first")
if ((DEP_SHOW || PAIRS || ORDER != "time_first") && is.na(DATA)) stop("--dep-show, --pairs and --order need --data")
if (!is.na(DATA)) seq_path <- file.path(data_dir, if (PAIRS) "sequences_pairs.rds" else "sequences.rds")
# Trailing-motion experiment (2026-11-28): B2 with the site's shorter speed and acceleration spans,
#   read from 02_cache/episodes_v2/sequences_pairs_trailing.rds (01_inputs/09_trailing_motion.R).
MOTION <- arg("motion", "step")
if (!MOTION %in% SEQ_MOTION) stop("Unknown --motion: ", MOTION)
if (MOTION != "step" && !PAIRS) stop("--motion=trailing is built for B2: add --data=episodes_v2 --pairs")
if (MOTION == "trailing") seq_path <- file.path(data_dir, "sequences_pairs_trailing.rds")
# Screen-spot experiment (owner, 2026-11-30): --spot reads the trailing cache with the screen-set channels of
#   01_inputs/10_screen_spot_cache.R (screen_set, the spot-relative level, position and pair channels,
#   highest and lowest level since the screen, depth against the handler, level hold frozen at the pick frame).
SPOT <- "--spot" %in% commandArgs(TRUE)
if (SPOT && MOTION != "trailing") stop("--spot is built for trailing B2: add --data=episodes_v2 --pairs --motion=trailing")
if (SPOT) seq_path <- file.path(data_dir, "sequences_pairs_trailing_spot.rds")
# No-history experiment (owner, 2026-11-28): --history=none keeps only what is known at the prediction frame.
# One history step (the "now" step, built exactly as the live model builds it), and the two memory summaries dropped:
#   level hold (seconds on one side of the screener) and contact memory
#   (closest handler-screener distance over the last 2 s and how long ago).
# Rows, architecture and every other input are unchanged.
HISTORY <- arg("history", "full")
if (!HISTORY %in% c("full", "none")) stop("Unknown --history: ", HISTORY)
if (HISTORY == "none" && MOTION != "trailing") stop("--history=none is built for trailing B2: add --data=episodes_v2 --pairs --motion=trailing")
# With --spot the highest and lowest level since the screen are running summaries of earlier frames too,
#   so they leave with the level hold (owner, 2026-12-05).
# Depth against the handler and the spot-relative measures stay.
NOHIST_FEATS <- c("lvl_hold", "lvl_max", "lvl_min")
NOHIST_CTX <- c("hs_min", "since_hs_min")
# In-game tendencies from earlier possessions only (owner, 2026-12-05):
#   --tendencies=prior swaps the context's five log shares for those of 01_inputs/11_prior_tendencies.R
#   (02_cache/episodes_v2/tendencies_prior.rds), where a screen earlier in the row's own possession no longer counts.
# Rows, architecture and every other input are unchanged.
TENDENCIES <- arg("tendencies", "game")
if (!TENDENCIES %in% c("game", "prior")) stop("Unknown --tendencies: ", TENDENCIES)
if (TENDENCIES == "prior" && is.na(DATA)) stop("--tendencies=prior is built for the episode rows: add --data=episodes_v2")
# History spacing and length experiment (owner, 2026-11-28): --spacing=<frames> between history moments (live 5,
#   0.2 s) and --moments=<n> moments counting now (live 9).
# Trailing B2 only, since its speeds no longer depend on the spacing.
# A history reaching back more than 1.6 s from the earliest row (-2 s) reads the wide trailing cache
#   (zz_Archive/49_wide_history_cache.R).
# Rows, inputs and architecture are otherwise unchanged.
SPACING <- as.integer(arg("spacing", as.character(SEQ_STEP)))
MOMENTS <- as.integer(arg("moments", "9"))
SPACING_TEST <- SPACING != SEQ_STEP || MOMENTS != 9L
if (is.na(SPACING) || is.na(MOMENTS) || SPACING < 1L || MOMENTS < 1L) stop("--spacing and --moments must be whole numbers of at least 1")
if (SPACING_TEST && MOTION != "trailing") stop("--spacing and --moments are built for trailing B2: add --data=episodes_v2 --pairs --motion=trailing")
if (SPACING_TEST && HISTORY == "none") stop("--history=none already has one moment")
LOOKBACK <- (MOMENTS - 1L) * SPACING
# With --spot the long histories read the wide cache with the screen-set channels
#   (01_inputs/10_screen_spot_cache.R --wide).
if (MOTION == "trailing" && LOOKBACK > 40L) seq_path <- file.path(data_dir, if (SPOT) "sequences_pairs_trailing_wide_spot.rds" else "sequences_pairs_trailing_wide.rds")
# Input-drop experiment (owner, 2026-11-29):
#   --drop=<input,input> leaves those player inputs out of every history moment.
# Position and presence stay, since mirroring and masking read them.
DROP_FEATS <- if (is.na(arg("drop", NA_character_))) character(0) else strsplit(arg("drop"), ",")[[1]]
if (length(DROP_FEATS) && MOTION != "trailing") stop("--drop is built for trailing B2: add --data=episodes_v2 --pairs --motion=trailing")
if (!all(DROP_FEATS %in% setdiff(SEQ_FEATS, c("x", "y", "present")))) stop("--drop takes player inputs other than x, y and present: ", paste(DROP_FEATS, collapse = ", "))
# Mirror experiment (owner, 2026-11-29):
#   --mirror=both trains on both sides of the floor and averages both at prediction.
MIRROR <- arg("mirror", "now")
if (!MIRROR %in% c("now", "both", "none")) stop("Unknown --mirror: ", MIRROR)
if (MIRROR != "now" && MOTION != "trailing") stop("--mirror=both and none are built for trailing B2: add --data=episodes_v2 --pairs --motion=trailing")
# Level-memory experiment (owner, 2026-11-29): --level-memory replaces the level-hold channel with this fold's level
#   memory from zz_Archive/54_level_memory.R (02_cache/episodes_v2/level_memory.rds):
#   seconds on the current side of a line set from the nine other games, changing side only after clearing a band,
#   + above and - below.
LEVEL_MEMORY <- "--level-memory" %in% commandArgs(TRUE)
if (LEVEL_MEMORY && (MOTION != "trailing" || SPACING_TEST)) stop("--level-memory is built for trailing B2 with the cache's own history spacing")
cat("Writing to", tf_dir, "\n")
dir.create(tf_dir, recursive = TRUE, showWarnings = FALSE)
out_path <- file.path(tf_dir, sprintf("seqheads_%d.rds", FOLD))
if (file.exists(out_path) && !"--force" %in% commandArgs(TRUE)) quit(save = "no")





## ═════════════════════════════════════════════════════════════════════════════
## 01 - SETTINGS ---------------------------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

# Training: random starts averaged (seeds 1 and 2 unless --seeds), epoch cap, early-stopping patience, batch size,
#   learning rate, weight decay.
N_SEEDS <- length(SEEDS)
MAX_EPOCHS <- as.integer(arg("max-epochs", "150"))     # lowered only for smoke tests
PATIENCE <- 15L
BATCH <- 128L
LR <- 5e-4
WD <- 5e-2

# Prediction frames drawn per screen each epoch, validation frame spacing, and history steps per player.
FRAMES_PER_EPOCH <- 3L
EVERY <- 3L
K_STEPS <- if (HISTORY == "none") 1L else MOMENTS





## ═════════════════════════════════════════════════════════════════════════════
## 02 - DATA AND FOLDS ---------------------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

# Step-1 rows and step-2 histories.
# `flat` reshapes the base array so that one row is one (frame, screen) pair.
L <- readRDS(if (is.na(DATA)) file.path(cache_dir, "logistic_per_frame.rds") else file.path(data_dir, "rows.rds"))
SQ <- readRDS(seq_path)
if (!is.na(DATA) && !identical(SQ$episode_rules, L$episode_rules)) stop(DATA, " rows and sequences were built under other episode rules")
if (MOTION == "trailing" && !identical(SQ$motion_version, TRAIL_VERSION)) stop(seq_path, " was built under other motion rules: rerun 01_inputs/09_trailing_motion.R")
# Every row's history must lie inside the stored frames, and without --spacing the cache's own step is used.
if (!SPACING_TEST && SPACING != SQ$step) stop(seq_path, " stores a ", SQ$step, "-frame step: pass --spacing")
if (min(L$X$off) - LOOKBACK < min(SQ$base_offs)) stop("A ", LOOKBACK, "-frame history reaches past ", seq_path, ": rerun zz_Archive/49_wide_history_cache.R with a longer reach")
if (!identical(L$rules, PAST_ONLY_RULES) || !identical(SQ$rules, PAST_ONLY_RULES) || !identical(SQ$screen_ids, L$P$id)) {
  stop("Inputs were built under other rules or for other screens: rerun 01_inputs/01_logistic_baseline.R and 01_inputs/02_build_sequences.R")
}
if (!is.na(VARIANT) && (!identical(SQ$variant, VARIANT) || !identical(SQ$feats, lane_feats(VARIANT)))) {
  stop(seq_path, " does not hold variant ", VARIANT, "'s features: rerun 01_inputs/02_build_sequences.R --variant=", VARIANT)
}

# Rows, coverages and the stored histories
X <- L$X
CALLS <- L$calls
base <- SQ$base
# --extra=hoop_speed: one more movement channel per player and frame, his speed away from (+) or toward (-) the hoop,
#   from the cached position and 0.2 s velocity (0 when he is absent).
# It does not change when the history is mirrored (the hoop is on y = 0), so it is not in SQ$flip.
if (identical(EXTRA, "hoop_speed")) {
  fx <- base[, , , "x"]
  fy <- base[, , , "y"]
  hv <- -((HOOP_X - fx) * base[, , , "vx"] - fy * base[, , , "vy"]) / pmax(hoop_dist(fx, fy), 1e-6)
  hv[base[, , , "present"] != 1] <- 0
  nm <- c(dimnames(base)[[4]], "hoop_v")
  base <- array(c(base, hv), c(dim(base)[1:3], length(nm)), dimnames = list(NULL, NULL, NULL, nm))
  SQ$feats <- nm
  rm(fx, fy, hv)
}
# --personnel: this fold's guard / wing / big probabilities as three channels per player (the same at every frame,
#   0 when he is absent), then the possession's memory as context (below).
if (PERSONNEL && !is.na(DATA)) {
  EP <- readRDS(file.path(data_dir, "positions.rds"))
  if (USE_MEMORY) stop("--data has no possession memory: add --memory=no")
  PI <- list(pos = EP$pos_hard, pos_hard = EP$pos_hard, pos_cols = EP$cols, screen_ids = EP$screen_ids, rules = EP$rules)
} else if (PERSONNEL) {
  PI <- readRDS(file.path(cache_dir, "experiments", "personnel", "inputs.rds"))
  if (!identical(PI$rules, PAST_ONLY_RULES) || !identical(PI$screen_ids, L$P$id)) stop("inputs.rds is stale: rerun 01_inputs/06_build_personnel.R")
}
# --positions=none leaves the position channels out (memory only).
if (PERSONNEL && POS_FORM != "none" && POS_INTO == "players") {
  pa <- (if (POS_FORM == "hard") PI$pos_hard else PI$pos)[[as.character(FOLD)]]
  if (POS_PLAYERS == "defenders") pa[, -(3:4), ] <- 0
  pres <- base[, , , "present"] == 1
  add <- lapply(seq_along(PI$pos_cols), function(k) {
    # [screens, players, frames] recycles the fold's [screens, players] matrix over frames, then [screens, frames,
    #   players].
    v <- aperm(array(pa[, , k], c(dim(base)[1], dim(base)[3], dim(base)[2])), c(1, 3, 2))
    v[!pres] <- 0
    v
  })
  nm <- c(dimnames(base)[[4]], PI$pos_cols)
  base <- array(c(base, unlist(add)), c(dim(base)[1:3], length(nm)), dimnames = list(NULL, NULL, NULL, nm))
  SQ$feats <- nm
  rm(add, pres)
}
# --level-memory: this fold's level memory takes the level-hold channel's place (same name, so the rest is unchanged).
level_memory <- NULL
if (LEVEL_MEMORY) {
  LM <- readRDS(file.path(data_dir, "level_memory.rds"))
  stopifnot(identical(LM$screen_ids, L$P$id), identical(LM$base_offs, SQ$base_offs), identical(LM$rules, SQ$rules),
            identical(LM$episode_rules, SQ$episode_rules), "lvl_hold" %in% SQ$feats)
  base[, , , "lvl_hold"] <- LM$channel[[as.character(FOLD)]]
  level_memory <- list(version = LM$version, lines = LM$lines[fold == FOLD], settings = LM$settings)
  rm(LM)
}
# --tendencies=prior: the five log shares from earlier possessions only, matched to the rows by screen and frame.
tendencies <- NULL
if (TENDENCIES == "prior") {
  TP <- readRDS(file.path(data_dir, "tendencies_prior.rds"))
  stopifnot(identical(TP$screen_ids, L$P$id), identical(TP$rules, SQ$rules), identical(TP$episode_rules, SQ$episode_rules),
            identical(TP$keys, L$X[, paste(id, off)]), identical(colnames(TP$lsf), paste0("lsf_", 1:5)),
            all(colnames(TP$lsf) %in% colnames(SQ$ctx)))
  SQ$ctx[, colnames(TP$lsf)] <- TP$lsf
  tendencies <- list(version = TP$version, made = TP$made)
  rm(TP)
}
# --history=none: the level-hold channel leaves the players' rows and the contact memory leaves the context.
if (HISTORY == "none") {
  keep <- !SQ$feats %in% NOHIST_FEATS
  base <- base[, , , keep, drop = FALSE]
  SQ$feats <- SQ$feats[keep]
  SQ$ctx <- SQ$ctx[, !colnames(SQ$ctx) %in% NOHIST_CTX, drop = FALSE]
  stopifnot(identical(dimnames(base)[[4]], SQ$feats), !any(NOHIST_FEATS %in% SQ$feats), !any(NOHIST_CTX %in% colnames(SQ$ctx)))
}
# --drop: the named inputs leave the players' rows.
if (length(DROP_FEATS)) {
  keep <- !SQ$feats %in% DROP_FEATS
  base <- base[, , , keep, drop = FALSE]
  SQ$feats <- SQ$feats[keep]
  stopifnot(identical(dimnames(base)[[4]], SQ$feats), !any(DROP_FEATS %in% SQ$feats))
}

# Sizes, flat histories, labels and context
NS <- dim(base)[1]
NB <- dim(base)[2]
NF <- dim(base)[4]
flat <- matrix(base, nrow = NS * NB)                      # row (b - 1) * NS + s, columns player-major within feature
y_all <- match(X$call, CALLS)
ctx_all <- SQ$ctx
# Timing experiment: this fold's step-1 inputs, every game estimated by models fitted without it
#   (zz_Archive/17_time_to_screen.R).
step1_cols <- character(0)
if (!is.na(TIMING) && TIMING != "none") {
  S1 <- readRDS(file.path(cache_dir, "experiments", "timing", "step1.rds"))
  if (!identical(S1$rules, PAST_ONLY_RULES) || !identical(S1$screen_ids, L$P$id)) stop("step1.rds is stale: rerun zz_Archive/17_time_to_screen.R")
  step1_cols <- if (TIMING == "physics") TTS_PHYSICS else TTS_LEARNED
  ctx_all <- cbind(ctx_all, S1$folds[[as.character(FOLD)]]$m[, step1_cols, drop = FALSE])
}
if (PERSONNEL && USE_MEMORY) ctx_all <- cbind(ctx_all, PI$mem)
# --pos-into=switch: per prediction row, the four screen players' groups from this fold's positions (12 columns,
#   0/1 for hard groups), fed to the switch part only.
# NULL otherwise, and the head is the live one.
sw_all <- NULL
if (PERSONNEL && POS_INTO == "switch" && !CONTROL) {
  pa <-(if (POS_FORM == "hard") PI$pos_hard else PI$pos)[[as.character(FOLD)]]
  sw_all <- do.call(cbind, lapply(1:4, function(s) pa[X$idx, s, , drop = TRUE]))
  colnames(sw_all) <- as.vector(t(outer(c("h", "s", "bd", "sd"), PI$pos_cols, paste, sep = "_")))
}

# Leave one game out: the fold's game is the test set, the next game in order validates, the other eight train.
games <- sort(unique(X$game_id))
val_g <- games[(match(FOLD, games) %% length(games)) + 1L]
# --data: only eligible rows train and validate.
fit_ok <- if (is.na(DATA)) rep(TRUE, nrow(X)) else X$eligible
tr <- which(!X$game_id %in% c(FOLD, val_g) & fit_ok)
va <- which(X$game_id == val_g & X$off %% EVERY == 0L & fit_ok)
te <- which(X$game_id == FOLD)
# Live and timing runs: validation frames are those with weight on the main curve, and the loss is weighted by it.
w_va <- rep(1, length(va))
if (WEIGHTED) {
  va <- which(X$game_id == val_g & X$off %% EVERY == 0L & window_weight(X$off, "main") > 0 & fit_ok)
  w_va <- window_weight(X$off[va], "main")
}
va_all <- which(X$game_id == val_g)
tr_by_screen <- split(tr, X$idx[tr])

#' Raw history [n, 10, K_STEPS, NF] for prediction rows r: now and every SPACING frames back (live 9 steps,
#'   now to -1.6 s), mirrored per row (R/past_only.R, seq_history).
#' SPACING is the cache's own step unless --spacing is given.
history <- function(r) seq_history(flat, NS, X$idx[r], X$off[r], K_STEPS, SQ$base_offs, SPACING, SQ$feats,
                                   if (MIRROR == "none") character(0) else SQ$flip)





## ═════════════════════════════════════════════════════════════════════════════
## 03 - STANDARDISATION --------------------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

# standardisation from the training screens (present player-frames only)
tr_s <- unique(X$idx[tr])
pres <- base[tr_s, , , "present"] == 1

# Means and spreads of each input
mu <- vapply(seq_len(NF), function(f) {
  v <- base[tr_s, , , f]
  mean(v[pres])
}, 0)
sdv <- vapply(seq_len(NF), function(f) {
  v <- base[tr_s, , , f]
  sd(v[pres])
}, 0)

# Flipped inputs keep 0 as their middle, and the present flag stays 0/1
mu[SQ$feats %in% SQ$flip] <- 0
sdv[sdv < 1e-6] <- 1
mu[SQ$feats == "present"] <- 0
sdv[SQ$feats == "present"] <- 1
# Lane experiment: each masked channel (roll distance, closing speed) from its valid training entries only;
#   its flag stays 0/1.
# Invalid entries are set to 0 after standardising (standardise_history, R/seq_transformer.R).
masked <- if (is.null(SQ$masked)) character(0) else SQ$masked
n_valid <- integer(0)
for (f in names(masked)) {
  k <- match(f, SQ$feats)
  ok <- base[tr_s, , , masked[[f]]] == 1
  n_valid[f] <- sum(ok)
  if (!n_valid[f]) stop("No valid training entries for ", f, " in fold ", FOLD)
  v <- base[tr_s, , , k]
  mu[k] <- mean(v[ok])
  sdv[k] <- sd(v[ok])
  if (!is.finite(sdv[k]) || sdv[k] < 1e-6) sdv[k] <- 1
}
for (f in unique(unname(masked))) {
  mu[SQ$feats == f] <- 0
  sdv[SQ$feats == f] <- 1
}
# Mirrored channels keep a zero centre so mirroring stays exact (a no-op unless a masked channel is mirrored).
if (length(masked)) {
  mu[SQ$feats %in% SQ$flip] <- 0
}
if (length(masked)) cat("Valid training entries:", paste(names(n_valid), n_valid, sep = " = ", collapse = ", "), "\n")
norm_x <- list(mu = mu, sdv = sdv, feats = SQ$feats, masked = masked)
# Model inputs for prediction rows r: standardised histories and context.
# The validation inputs are built once.
as_x <- function(r) standardise_history(history(r), norm_x)
cmu <- colMeans(ctx_all[tr, ])
csd <- apply(ctx_all[tr, ], 2, sd)
csd[csd < 1e-6] <- 1
as_c <- function(r) torch_tensor(scale(ctx_all[r, , drop = FALSE], cmu, csd))
# The switch part's position inputs (0/1, left unstandardised), or NULL for the live head.
as_s <- function(r) if (is.null(sw_all)) NULL else torch_tensor(sw_all[r, , drop = FALSE])
Xva <- as_x(va)
Cva <- as_c(va)
Sva <- as_s(va)
Yva <- torch_tensor(y_all[va], dtype = torch_long())
Wva <- torch_tensor(w_va / sum(w_va))
# --mirror=both: the sign that sends a standardised history to the other side of the floor (-1 on the mirrored channels,
#   whose centre is 0, so the flip is exact; masked entries stay 0).
FLIP_K <- which(SQ$feats %in% SQ$flip)
SGN <- torch_tensor(ifelse(seq_len(NF) %in% FLIP_K, -1, 1))
#' Training inputs: half the rows flipped at random under --mirror=both, unchanged otherwise.
train_x <- function(r) {
  xt <- as_x(r)
  if (MIRROR != "both") return(xt)
  fac <- matrix(1, length(r), NF)
  fac[runif(length(r)) < 0.5, FLIP_K] <- -1
  xt * torch_tensor(array(fac, c(length(r), 1, 1, NF)))
}
#' Joint log probabilities, the two sides averaged (in probability) under --mirror=both.
both_logp <- function(net, xt, ct, st) {
  lp <- joint_logp(net(xt, ct, st))
  if (MIRROR != "both") return(lp)
  torch_logsumexp(torch_stack(list(lp, joint_logp(net(xt * SGN, ct, st))), dim = 1), dim = 1) - log(2)
}





## ═════════════════════════════════════════════════════════════════════════════
## 04 - TRAINING ---------------------------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

# Loss: mean −log P(True Joint Call).
# Each random start's best network is saved here.
nll <- function(logits, yy) -joint_logp(logits)$gather(2, yy$unsqueeze(2))$mean()
# Validation loss: weighted by the time curve in the timing experiment (equal weights otherwise, the same as nll).
nll_va <- function(lp) -(lp$gather(2, Yva$unsqueeze(2))$squeeze(2) * Wva)$sum()
net_path <- function(seed) file.path(tf_dir, sprintf("seqheads_%d_seed%d.pt", FOLD, seed))

t0 <- Sys.time()
# One random start: train with early stopping on the validation game, then predict the test game with the best weights.
fit_seed <- function(seed) {
  # Seeded start
  torch_manual_seed(seed)
  set.seed(seed)
  net <- seq_heads_transformer(n_feat = NF, n_ctx = ncol(ctx_all), n_steps = K_STEPS, n_sw = if (is.null(sw_all)) 0L else ncol(sw_all), dep_show = DEP_SHOW, order = ORDER,
                               split = PERSONNEL && POS_INTO == "switch")

  # Optimiser and the best epoch so far
  opt <- optim_adamw(net$parameters, lr = LR, weight_decay = WD)
  best <- Inf
  best_state <- NULL
  best_ep <- 0L
  curve <- list()
  # Each epoch draws FRAMES_PER_EPOCH fresh frames per training screen and shuffles them into batches.
  for (ep in seq_len(MAX_EPOCHS)) {
    net$train()
    draw <- unlist(lapply(tr_by_screen, function(rr) rr[sample.int(length(rr), FRAMES_PER_EPOCH)]), use.names = FALSE)
    draw <- sample(draw)
    batches <- split(draw, ceiling(seq_along(draw) / BATCH))
    nb <- length(batches)
    # Fold a one-row last batch into the batch before it.
    if (nb > 1 && length(batches[[nb]]) == 1) {
      batches[[nb - 1]] <- c(batches[[nb - 1]], batches[[nb]])
      batches[[nb]] <- NULL
    }

    # One pass over the batches
    tot <- 0
    for (b in batches) {
      loss <- nll(net(train_x(b), as_c(b), as_s(b)), torch_tensor(y_all[b], dtype = torch_long()))
      opt$zero_grad()
      loss$backward()
      opt$step()
      tot <- tot + loss$item() * length(b)
    }
    # Validation loss: keep the best epoch's weights and stop after PATIENCE epochs without improvement.
    net$eval()
    vl <- with_no_grad(nll_va(both_logp(net, Xva, Cva, Sva))$item())
    curve[[ep]] <- data.table(seed = seed, epoch = ep, train = tot / length(draw), val = vl)
    if (vl < best - 1e-4) {
      best <- vl
      best_ep <- ep
      best_state <- lapply(net$state_dict(), function(t) t$clone())
    } else if (ep - best_ep >= PATIENCE) break
  }
  # Predict the test game in chunks of 2,000 rows: joint and per-head probabilities, and the screen four's attention.
  net$load_state_dict(best_state)
  net$eval()
  torch_save(net, net_path(seed))
  chunks <- split(te, ceiling(seq_along(te) / 2000))
  # --mirror=both: each output is the average of the two sides.
  parts <- lapply(chunks, function(r) {
    # Each test chunk: forecasts, head probabilities and screen-four attention
    xt <- as_x(r)
    sides <- lapply(if (MIRROR == "both") list(xt, xt * SGN) else list(xt), function(x) {
      o <- with_no_grad(net(x, as_c(r), as_s(r), return_attention = TRUE))
      w <- as_array(o$attention[[length(o$attention)]])
      list(prob = as_array(joint_logp(o$logits)$exp()), heads = as_array(torch_sigmoid(o$logits)),
           att = apply(w[, , 1:4, , drop = FALSE], c(1, 4), mean))
    })
    lapply(setNames(nm = c("prob", "heads", "att")), function(k) Reduce(`+`, lapply(sides, `[[`, k)) / length(sides))
  })
  # Live and timing runs: the validation game's joint-call probabilities at every frame, for selection scores later.
  val_prob <- NULL
  if (WEIGHTED) {
    vchunks <- split(va_all, ceiling(seq_along(va_all) / 2000))
    val_prob <- do.call(rbind, lapply(vchunks, function(r) as_array(with_no_grad(both_logp(net, as_x(r), as_c(r), as_s(r))$exp()))))
  }

  # Test outputs, the loss curve and the validation forecasts
  list(prob = do.call(rbind, lapply(parts, `[[`, "prob")), heads = do.call(rbind, lapply(parts, `[[`, "heads")),
       att = do.call(rbind, lapply(parts, `[[`, "att")), curve = rbindlist(curve), best_ep = best_ep, best_val = best,
       val_prob = val_prob)
}





## ═════════════════════════════════════════════════════════════════════════════
## 05 - AVERAGE THE RANDOM STARTS AND SAVE -------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

fits <- lapply(SEEDS, fit_seed)
avg <- function(k) Reduce(`+`, lapply(fits, `[[`, k)) / N_SEEDS
saved <- list(variant = "seqheads", test_game = FOLD, val_game = val_g, rows = te, prob = avg("prob"), heads = avg("heads"),
              att = avg("att"), curves = rbindlist(lapply(fits, `[[`, "curve")),
              best = data.table(seed = SEEDS, epoch = vapply(fits, `[[`, 0L, "best_ep"), val_logloss = vapply(fits, `[[`, 0, "best_val")),
              seconds = as.numeric(Sys.time() - t0, units = "secs"), nets = vapply(SEEDS, net_path, ""),
              norm = list(mu = mu, sdv = sdv, cmu = cmu, csd = csd), k_steps = K_STEPS, rules = PAST_ONLY_RULES,
              screen_ids = L$P$id)
# Lane experiment: which variant and seeds, its feature axis and masks, and how many valid entries set the scaling.
if (!is.na(VARIANT)) {
  saved$lane <- list(variant = VARIANT, seeds = SEEDS, feats = SQ$feats, masked = masked, n_valid = n_valid,
                     settings = list(MAX_EPOCHS = MAX_EPOCHS, PATIENCE = PATIENCE, BATCH = BATCH, LR = LR, WD = WD,
                                     FRAMES_PER_EPOCH = FRAMES_PER_EPOCH, EVERY = EVERY, K_STEPS = K_STEPS))
  saved$norm$feats <- SQ$feats
  saved$norm$masked <- masked
}
# Live and timing runs: the stopping curve, the starts, and the validation game's predictions.
# Timing experiment: which version, the step-1 columns added and the feature axis.
if (WEIGHTED) {
  saved$stopping <- list(curve = "main", seeds = SEEDS,
                         settings = list(MAX_EPOCHS = MAX_EPOCHS, PATIENCE = PATIENCE, BATCH = BATCH, LR = LR, WD = WD,
                                         FRAMES_PER_EPOCH = FRAMES_PER_EPOCH, EVERY = EVERY, K_STEPS = K_STEPS))
  saved$val_rows <- va_all
  saved$val_prob <- avg("val_prob")
}
if (!is.na(TIMING)) {
  saved$timing <- list(version = TIMING, extra = EXTRA, feats = SQ$feats, seeds = SEEDS, step1_cols = step1_cols,
                       curve = "main", ctx_cols = colnames(ctx_all), settings = saved$stopping$settings)
}

# Personnel experiment: position settings, columns and the positions file's date
if (PERSONNEL) {
  saved$personnel <- list(positions = POS_FORM, pos_players = POS_PLAYERS, pos_into = POS_INTO, sw_cols = colnames(sw_all), memory = USE_MEMORY, feats = SQ$feats, ctx_cols = colnames(ctx_all), seeds = SEEDS, curve = "main",
                          positions_made = readRDS(file.path(cache_dir, "experiments", "personnel", "positions_by_fold.rds"))$made,
                          settings = saved$stopping$settings)
}

# The run's options and the episode data's settings
if (!is.na(OUT_DIR)) saved$run <- list(out_dir = tf_dir, args = commandArgs(TRUE))
if (!is.na(DATA)) saved$data <- list(name = DATA, episode_rules = L$episode_rules, train_rows = length(tr), val_rows = length(va), dep_show = DEP_SHOW, pairs = PAIRS, order = ORDER, pair_version = SQ$pair_version,
                                       motion = MOTION, motion_version = SQ$motion_version, history = HISTORY,
                                       dropped_feats = c(if (HISTORY == "none") NOHIST_FEATS, DROP_FEATS),
                                       dropped_ctx = if (HISTORY == "none") NOHIST_CTX else character(0),
                                       spacing = SPACING, moments = K_STEPS, lookback = (K_STEPS - 1L) * SPACING, mirror = MIRROR, level_memory = level_memory, spot_version = SQ$spot_version,
                                       cache = basename(seq_path), feats = SQ$feats, ctx_cols = colnames(ctx_all),
                                       tendencies = tendencies)
if (PAIRS) {
  saved$norm$feats <- SQ$feats
  saved$norm$masked <- masked
}

# Save and report
saveRDS(saved, out_path)
message(sprintf("seqheads fold %d: best epochs %s, val log loss %s, %.0f s", FOLD,
                paste(vapply(fits, `[[`, 0L, "best_ep"), collapse = "/"),
                paste(round(vapply(fits, `[[`, 0, "best_val"), 3), collapse = "/"), as.numeric(Sys.time() - t0, units = "secs")))
