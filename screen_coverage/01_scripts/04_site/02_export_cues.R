## ═════════════════════════════════════════════════════════════════════════════
# Screen coverage, 04_site/02: the play viewer's observed cues (coverage product plan Phase 7, 2026-11-28).
#   Rscript screen_coverage/01_scripts/04_site/02_export_cues.R
#
# Writes web/public/data/coverage_cues.json, read by the viewer's Screen Coverage Prediction card,
#   which shows each defender's cues beside his options (web/src/components/CoveragePanel.svelte, web/src/lib/cues.ts).
#
# The plan keeps three layers apart: the forecast (coverage_frames.json, 04_site/01_export_live.R), the observed cues
#   (this file) and the recorded coverage.
# The cues are measurements only, at every frame from -2 s to +1.5 s around the pick frame,
#   for the two screen defenders:
#   depth      how much farther from the rim than the screener he stands, in feet (+ higher, - deeper)
#   distance   his distance to the ball handler and to the screener, in feet
#   closing    how fast each distance shrank over the last 0.08 s, in feet per second (+ closing, - opening)
# They are the same numbers the live model reads (lvl and the pair channels of its episode cache,
#   R/past_only.R and R/pair_geometry.R).
# Since trailing B2 went live (zz_Archive/47_promote_trailing.R) that cache is sequences_pairs_trailing.rds,
#   so each cue comes from the positions at that frame and 0.08 s before it, never a later one,
#   null where the player is not tracked in the screen's possession.
# The cache is picked from the live folds' motion rule.
# Nothing here reads the recorded coverage, the forecast or the episode stop.
## ═════════════════════════════════════════════════════════════════════════════

# Repository root, three folders above this script
source_root <- function() {
  args <- commandArgs(FALSE)
  script <- sub("^--file=", "", grep("^--file=", args, value = TRUE))
  normalizePath(file.path(dirname(normalizePath(script)), "..", "..", ".."), winslash = "/")
}
root <- source_root()

# Helpers, folders and the file version
source(file.path(root, "screen_coverage", "01_scripts", "R", "predictions.R"))
source(file.path(root, "screen_coverage", "01_scripts", "R", "past_only.R"))
source(file.path(root, "screen_coverage", "01_scripts", "R", "episode_eligibility.R"))
ep_dir <- file.path(root, "screen_coverage", "02_cache", "episodes_v2")
data_dir <- file.path(root, "web", "public", "data")
SCHEMA <- 1L
# Cues v2 (2026-11-28) measure closing speed over 0.08 s, the trailing rule the live model reads. v1 used 0.2 s.
CUES <- "cues v2 (2026-11-28): screen defenders' depth, distance and closing speed (over 0.08 s) to the handler and the screener"
CUE_SPAN <- "0.08 s"
OFFS <- DOMAIN_START:WINDOW_END





## ═════════════════════════════════════════════════════════════════════════════
## 01 - THE MEASUREMENTS -------------------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

RW <- readRDS(file.path(ep_dir, "rows.rds"))
P <- RW$P
# The live folds' history cache: the trailing one for trailing B2, which these cues describe.
motion <- readRDS(file.path(root, "screen_coverage", "02_cache", "tf", sprintf("seqheads_%d.rds", min(P$game_id))))$episodes$data$motion
if (!identical(motion, "trailing")) stop("The live folds are not trailing B2: these cues measure closing over ", CUE_SPAN)
SQ <- readRDS(file.path(ep_dir, "sequences_pairs_trailing.rds"))
stopifnot(identical(SQ$screen_ids, P$id), all(OFFS %in% SQ$base_offs), identical(SQ$motion_version, TRAIL_VERSION))
# Token rows 1-4 are the handler, screener, handler's defender and screener's defender.
stopifnot(identical(unname(SQ$roster[, 1:4]), unname(as.matrix(P[, .(H, S, BD, SD)]))))
b <- match(OFFS, SQ$base_offs)
A <- SQ$base[, b, , , drop = FALSE]

# Checks: each distance is the length of its offset, and depth is the hoop distance less the screener's.
for (r in 3:4) {
  for (to in c("to_h", "to_s")) {
    d <- A[, , r, paste0(to, "_d")]
    dx <- sqrt(A[, , r, paste0(to, "_x")]^2 + A[, , r, paste0(to, "_y")]^2)
    stopifnot(max(abs(d - dx)) < 1e-6)
  }
  on <- A[, , r, "present"] == 1 & A[, , 2, "present"] == 1
  stopifnot(max(abs((A[, , r, "lvl"] - (A[, , r, "hoop_dist"] - A[, , 2, "hoop_dist"]))[on])) < 1e-6)
}

# Tenths of a foot (or foot per second), null where not measured.
tenth <- function(v, ok) {
  out <- as.integer(round(10 * v))
  out[!ok] <- NA_integer_
  out
}

# Depth and the two distances and closing speeds for defender row r of screen k
one <- function(k, r) {
  pres <- A[k, , r, "present"] == 1 & A[k, , 2, "present"] == 1
  hok <- A[k, , r, "to_h_ok"] == 1
  sok <- A[k, , r, "to_s_ok"] == 1
  list(lvl = tenth(A[k, , r, "lvl"], pres),
       h_d = tenth(A[k, , r, "to_h_d"], hok), h_c = tenth(A[k, , r, "to_h_close"], hok),
       s_d = tenth(A[k, , r, "to_s_d"], sok), s_c = tenth(A[k, , r, "to_s_close"], sok))
}

# One entry per screen, both screen defenders
screens <- lapply(seq_len(nrow(P)), function(k) {
  list(id = P$id[k], f0 = P$f0[k], h = P$H[k], s = P$S[k], bd_id = P$BD[k], sd_id = P$SD[k], bd = one(k, 3L), sd = one(k, 4L))
})

# Coverage of the measurements: frames with each cue, and a plausibility check on the ranges
#   (a half court is 47 ft long, so no distance can pass the court's diagonal,
#   and no closing speed can pass a sprint of about 30 ft/s by much).
got <- function(f) mean(unlist(lapply(screens, function(s) c(!is.na(s$bd[[f]]), !is.na(s$sd[[f]])))))
avail <- vapply(c("lvl", "h_d", "h_c", "s_d", "s_c"), got, 0)
d_all <- unlist(lapply(screens, function(s) c(s$bd$h_d, s$bd$s_d, s$sd$h_d, s$sd$s_d)))
c_all <- unlist(lapply(screens, function(s) c(s$bd$h_c, s$bd$s_c, s$sd$h_c, s$sd$s_c)))

# Distances must stay inside the court
stopifnot(all(d_all >= 0, na.rm = TRUE), max(d_all, na.rm = TRUE) <= 1050)

# Report
cat(sprintf("Measured share of frames: %s\n", paste(sprintf("%s %.1f%%", names(avail), 100 * avail), collapse = ", ")))
cat(sprintf("Closing speed: 1st to 99th percentile %.1f to %.1f ft/s, largest |%.1f|\n",
            quantile(c_all, 0.01, na.rm = TRUE) / 10, quantile(c_all, 0.99, na.rm = TRUE) / 10,
            max(abs(c_all), na.rm = TRUE) / 10))





## ═════════════════════════════════════════════════════════════════════════════
## 02 - WRITE ------------------------------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

fields <- list(lvl = "depth: feet farther from the rim than the screener (+ higher, - deeper)",
               h_d = "feet to the ball handler", h_c = "closing speed on the ball handler, ft/s (+ closing, - opening)",
               s_d = "feet to the screener", s_c = "closing speed on the screener, ft/s (+ closing, - opening)")

# Write
jsonlite::write_json(list(schema_version = SCHEMA, cues = CUES, source = paste(SQ$pair_version, SQ$motion_version, sep = " · "),
                          closing_span = CUE_SPAN, fps = FPS,
                          offsets = range(OFFS), units = "tenths (divide by 10)", fields = fields,
                          generated = format(Sys.time(), "%Y-%m-%d %H:%M"), possessions = split(screens, P$poss)),
                     file.path(data_dir, "coverage_cues.json"), auto_unbox = TRUE, na = "null")
cat(sprintf("Wrote coverage_cues.json (schema %d): %d screens, %d frames each\n", SCHEMA, length(screens), length(OFFS)))
