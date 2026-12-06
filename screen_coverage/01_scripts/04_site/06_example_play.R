## ═════════════════════════════════════════════════════════════════════════════
# Screen coverage, 04_site/06: frame-by-frame data for the Example Play on the reads pages.
#   Rscript screen_coverage/01_scripts/04_site/06_example_play.R
#
# One screen (Fall for Marcos, Barcelona vs Gran Canaria,
#   pick-188630-1-12) at every frame from -2 s to +1 s around the pick frame.
# Everything comes from the same caches the live model was scored on,
#   so a page can replay the model's inputs and predictions:
#   players   court positions of all ten at every stored frame from -3.6 s (for the 1.6 s trails),
#               in the pages' half court drawing (10 px per ft, hoop at the top)
#   inputs    the four screen players' movement inputs that the live model reads, such as level, level change,
#               time held at a level, speed and speed change (since trailing B2 went live on 2026-11-28,
#               from episodes_v2/sequences_pairs_trailing.rds, the histories it reads; turn left out since 2026-11-29),
#               and the screen-wide numbers (logistic_per_frame.rds and the context matrix)
#   probs     the live transformer's five probabilities (held out,
#               4 random starts averaged) and the logistic baseline's, both in percent
#
# Writes screen_coverage/03_outputs/example_play/example_play.json.
# The reads pages embed a copy of it.
## ═════════════════════════════════════════════════════════════════════════════

# Packages
suppressPackageStartupMessages({
  library(data.table)
  library(jsonlite)
})

# Repository root, three folders above this script
args <- commandArgs(FALSE)
script <- sub("^--file=", "", grep("^--file=", args, value = TRUE))
root <- normalizePath(file.path(dirname(normalizePath(script)), "..", "..", ".."), winslash = "/")

# Shared helpers · past-only rules and the saved-model loaders
source(file.path(root, "screen_coverage", "01_scripts", "R", "past_only.R"))
source(file.path(root, "screen_coverage", "01_scripts", "R", "predictions.R"))

# Output folder and the one screen the pages replay
out_dir <- file.path(root, "screen_coverage", "03_outputs", "example_play")
dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)
SCREEN <- "pick-188630-1-12"





## ═════════════════════════════════════════════════════════════════════════════
## 01 - THE SCREEN IN EACH CACHE ------------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

# The graded rows, the live forecasts and the stored histories, all on the same screens
L <- load_logistic(root)
SQ <- load_seqheads(root)
S <- readRDS(file.path(root, "screen_coverage", "02_cache", "sequences.rds"))
stopifnot(identical(S$screen_ids, L$P$id), identical(S$rules, L$rules), nrow(S$ctx) == nrow(L$X))

# This screen's place in the histories and its 76 prediction frames (-2 s to +1 s)
k <- match(SCREEN, S$screen_ids)
rows <- which(L$X$id == SCREEN)
X <- L$X[rows]
stopifnot(!is.na(k), length(rows) == 76L, identical(X$off, -50:25))

# Names from the game's rosters, in the sequence roster order (handler, screener, their defenders, the other six).
gd <- fromJSON(file.path(root, "data", "matches", "188630", "188630_game_data.json"))
ros <- rbind(data.table(pid = gd$homeTeam$players$playerId, last = gd$homeTeam$players$lastName),
             data.table(pid = gd$awayTeam$players$playerId, last = gd$awayTeam$players$lastName))
ids <- S$roster[k, ]
names_10 <- ros$last[match(ids, ros$pid)]





## ═════════════════════════════════════════════════════════════════════════════
## 02 - POSITIONS, INPUTS AND PROBABILITIES -------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

# Court feet to the pages' drawing: 10 px per ft, hoop at (260, 65.7), baseline at y = 14.
to_svg <- function(x, y) list(sx = round(260 + 10 * y, 1), sy = round(14 + 10 * (45.93 - x), 1))

# Every stored frame's positions for this screen, kept only where a player is tracked
B <- S$base[k, , , ]
present <- B[, , "present"] == 1
pos <- lapply(seq_along(S$base_offs), function(o) {
  p <- to_svg(B[o, , "x"], B[o, , "y"])
  lapply(1:10, function(j) if (present[o, j]) c(p$sx[j], p$sy[j]) else NULL)
})

# All 16 movement inputs of the four screen players at each predicted frame, before standardising.
# The model mirrors the y-type columns so the screener is on the y >= 0 side at the prediction frame (R/past_only.R,
#   seq_history), so they are mirrored here the same way.
# The inputs come from the live model's own history cache (the trailing cache,
#   with the screen-set channels since 2026-11-30).
# Its positions match sequences.rds, so the court drawing and the mirroring are unchanged.
live_fold <- readRDS(file.path(root, "screen_coverage", "02_cache", "tf", "seqheads_188630.rds"))
TR <- readRDS(file.path(root, "screen_coverage", "02_cache", "episodes_v2", live_fold$episodes$data$cache))

# Find the screen in the live model's cache and check it matches the older cache
kt <- match(SCREEN, TR$screen_ids)
stopifnot(!is.na(kt), identical(TR$motion_version, TRAIL_VERSION), identical(TR$roster[kt, ], S$roster[k, ]),
          all(S$feats %in% TR$feats), all(X$off %in% TR$base_offs))

# Line up the predicted frames in both caches and check the four screen players' positions agree
BT <- TR$base[kt, , , ]
at <- match(X$off, S$base_offs)
att <- match(X$off, TR$base_offs)
stopifnot(max(abs(BT[att, 1:4, c("x", "y")] - B[at, 1:4, c("x", "y")]), na.rm = TRUE) < 1e-9)

# Mirror sign at each frame (-1 when the screener is on the y < 0 side)
flip <- ifelse(B[at, 2, "y"] < 0, -1, 1)
# One input for the four screen players, mirrored like the model's and rounded for the page
four <- function(f) {
  m <- BT[att, 1:4, f]
  if (f %in% TR$flip) m <- m * flip
  round(m, if (f %in% c("turn", "present", "screen_set")) 0 else if (f == "lvl_hold") 2 else 1)
}
# Only the movement inputs the live networks read (turn left out since 2026-11-29, zz_Archive/52_promote_noturn.R),
#   plus the screen-set player inputs when the live networks read them (zz_Archive/58_promote_spot.R).
# Pair channels are not shown.
live_feats <- live_fold$norm$feats
SPOT_PLAYER <- c("screen_set", "lvl_s", "lvl_v_s", "rel_sx", "rel_sy", "lvl_max", "lvl_min", "lvl_h")
shown <- c(S$feats[S$feats %in% live_feats], SPOT_PLAYER[SPOT_PLAYER %in% live_feats])

# Each shown input as a frames x players table
inputs <- setNames(lapply(shown, four), shown)

# Screen-wide numbers at each frame · time to act, handler-screener gap, closeness, closest gap so far and how long ago,
#   screens counted in the tendencies
ctx <- S$ctx[rows, ]
screen <- list(tta = round(X$tta_now, 1), d_hs = round(X$d_hs, 1), closeness = round(X$closeness, 2),
               hs_min = round(ctx[, "hs_min"], 1), since_hs_min = round(ctx[, "since_hs_min"], 2),
               n_so_far = as.integer(attr(load_tendencies(root, L), "n_counted")[rows]))

# Live and baseline probabilities in percent
probs <- list(live = round(100 * SQ$prob[rows, ], 1), baseline = round(100 * load_baseline(root, L)[rows, ], 1))
stopifnot(!anyNA(probs$live), !anyNA(probs$baseline))

# Write the pages' data file
out <- list(screen = SCREEN, game = 188630, call = X$call[1], calls = L$calls, offs = X$off,
            base_offs = S$base_offs, names = names_10, ids = ids, pos = pos, inputs = inputs, screen_wide = screen,
            probs = probs, generated = format(Sys.Date()))
write_json(out, file.path(out_dir, "example_play.json"), auto_unbox = TRUE, null = "null", digits = NA)

# Report the screen and its forecast at -0.4 s
cat("Example play written:", SCREEN, "|", names_10[1:4], "| call", X$call[1], "\n")
cat("At -0.4 s:", paste(sprintf("%s %.0f%%", L$calls, probs$live[X$off == -10L, ]), collapse = ", "), "\n")
