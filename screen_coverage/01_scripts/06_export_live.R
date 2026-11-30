## ═════════════════════════════════════════════════════════════════════════════
# Screen coverage, step 6: the play viewer's live forecasts (export schema 2, coverage product plan Phase 7,
# 2026-11-28).
#   Rscript screen_coverage/01_scripts/06_export_live.R
#
# Writes web/public/data/coverage_frames.json, read by the viewer's Screen Coverage Prediction card
# (web/src/components/CoveragePanel.svelte, web/src/lib/coverage.ts), and web/public/data/coverage_attention.json for
# the Model Attention toggle.
#
# The live model (since 2026-11-28, 47_promote_trailing.R) forecasts every five-coverage screen on the episode rows of
# 39_episode_predictions.R: each frame from -2 s to +1.5 s around the pick frame, from what had happened by that
# frame, each game from the network trained without it. The file keeps three things apart, as the plan asks:
#   forecast   the five held-out probabilities (whole percent) at every eligible frame, null elsewhere, and each
#              frame's status (eligible, or why there is no forecast: short history, a screen player missing, another
#              possession, or after the episode stopped)
#   stop       when and why the screen's forecast ends (the handler's pass, the next screen or hand-off, a dead ball or
#              the end of the chance), from 37_audit_timing.R's per-screen table
#   recorded   SkillCorner's coverage for the whole screen. Nothing in the forecast or its status reads it
# Schema 1 (until 2026-11-28) held the 1,463 old screens from -2 s to +1 s with `call` and `p` at the top level. The
# loader refuses any other schema version.
## ═════════════════════════════════════════════════════════════════════════════

source_root <- function() {
  args <- commandArgs(FALSE)
  script <- sub("^--file=", "", grep("^--file=", args, value = TRUE))
  normalizePath(file.path(dirname(normalizePath(script)), "..", ".."), winslash = "/")
}
root <- source_root()
source(file.path(root, "screen_coverage", "01_scripts", "R", "predictions.R"))
source(file.path(root, "screen_coverage", "01_scripts", "R", "past_only.R"))
source(file.path(root, "screen_coverage", "01_scripts", "R", "episode_eligibility.R"))
cache_dir <- file.path(root, "screen_coverage", "02_cache")
ep_dir <- file.path(cache_dir, "episodes_v2")
data_dir <- file.path(root, "web", "public", "data")
SCHEMA <- 2L
RELEASE <- LIVE_RELEASE
OFFS <- DOMAIN_START:WINDOW_END
STATUS <- c("eligible", "short_history", "players_missing", "other_possession", "after_stop")





## ═════════════════════════════════════════════════════════════════════════════
## 01 - FORECASTS AND STATUS ---------------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

RW <- readRDS(file.path(ep_dir, "rows.rds"))
P <- RW$P
X <- RW$X
calls <- RW$calls
games <- sort(unique(P$game_id))
# The live folds' held-out forecasts on the episode rows.
prob <- matrix(NA_real_, nrow(X), length(calls))
att <- matrix(NA_real_, nrow(X), 10L)
for (g in games) {
  o <- readRDS(file.path(cache_dir, "tf", sprintf("seqheads_%d.rds", g)))
  e <- o$episodes
  if (is.null(e)) stop("The live fold for game ", g, " has no episode forecasts: run 47_promote_trailing.R")
  stopifnot(identical(e$screen_ids, P$id), identical(o$rules, RW$rules), all(X$game_id[e$rows] == g))
  prob[e$rows, ] <- e$prob
  att[e$rows, ] <- e$att
}
stopifnot(!anyNA(prob[X$eligible, ]))

# Each frame's status from the eligibility rows (R/episode_eligibility.R), and each screen's stop.
E <- readRDS(file.path(cache_dir, "eligibility_rows.rds"))
stopifnot(identical(E$rules, EPISODE_RULES), identical(RW$episode_rules, EPISODE_RULES))
ER <- E$rows[id %in% P$id & off %in% OFFS, .(id, off, reason)]
stopifnot(nrow(ER) == nrow(P) * length(OFFS), all(ER$reason %in% STATUS))
ps <- fread(file.path(root, "screen_coverage", "03_outputs", "timing_audit", "per_screen.csv"))[id %in% P$id]
stopifnot(nrow(ps) == nrow(P))
# Eligible here means a forecast exists: every eligible eligibility row is an eligible episode row.
xe <- X[eligible == TRUE, paste(id, off)]
stopifnot(setequal(xe, ER[reason == "eligible", paste(id, off)]))

pct <- function(v) as.integer(round(100 * v))
xrow <- split(seq_len(nrow(X)), X$id)
erow <- split(seq_len(nrow(ER)), ER$id)
screens <- lapply(seq_len(nrow(P)), function(k) {
  sid <- P$id[k]
  st <- ER[erow[[sid]]][order(off)]
  r <- xrow[[sid]]
  at <- match(OFFS, X$off[r])
  ok <- st$reason == "eligible"
  p <- lapply(seq_along(calls), function(j) {
    v <- rep(NA_integer_, length(OFFS))
    v[ok] <- pct(prob[r[at[ok]], j])
    v
  })
  s <- ps[match(sid, ps$id)]
  list(id = sid, f0 = P$f0[k], h = P$H[k], s = P$S[k], bd = P$BD[k], sd = P$SD[k],
       forecast = list(p = p, status = match(st$reason, STATUS) - 1L),
       stop = if (is.na(s$stop_t)) NULL else list(t = s$stop_t, kind = s$stop_kind),
       recorded = list(call = P$call[k]))
})
# Rounding check: whole percents of each eligible frame sum to 100 within the rounding of five numbers.
sums <- unlist(lapply(screens, function(s) Reduce(`+`, s$forecast$p)), use.names = FALSE)
stopifnot(all(abs(sums[!is.na(sums)] - 100) <= 3))
by_poss <- split(screens, P$poss)
jsonlite::write_json(list(schema_version = SCHEMA, model = SEQ_MODEL, release = RELEASE, rules = RW$rules,
                          episode_rules = EPISODE_RULES, fps = FPS, offsets = range(OFFS), calls = calls,
                          status_codes = STATUS,
                          held_out = "each game forecast by the networks trained without it (10 folds, 4 starts each)",
                          generated = format(Sys.time(), "%Y-%m-%d %H:%M"), possessions = by_poss),
                     file.path(data_dir, "coverage_frames.json"), auto_unbox = TRUE, na = "null", null = "null")
cat(sprintf("Wrote coverage_frames.json (schema %d): %d screens in %d possessions, %d eligible frames of %d\n", SCHEMA,
            length(screens), length(by_poss), sum(ER$reason == "eligible"), nrow(ER)))





## ═════════════════════════════════════════════════════════════════════════════
## 02 - ATTENTION FOR THE MODEL ATTENTION TOGGLE -------------------------------
## ═════════════════════════════════════════════════════════════════════════════

# web/public/data/coverage_attention.json: per screen, its players (roster: the four of the screen first) and, at
# every frame, which roster player sits in token rows 5-10 (k, 0-based) and the whole-percent share of the four screen
# players' attention going to each of the ten rows (w), null where the frame has no forecast. Loaded by the site only
# when the toggle is on. The roster is fixed per screen (the other six as of -2 s, 39_episode_predictions.R).
roster <- readRDS(file.path(ep_dir, "sequences.rds"))$roster
att_screens <- lapply(seq_len(nrow(P)), function(k) {
  sid <- P$id[k]
  r <- xrow[[sid]]
  at <- match(OFFS, X$off[r])
  ok <- ER[erow[[sid]]][order(off)]$reason == "eligible"
  list(id = sid, f0 = P$f0[k], r = roster[k, ], k = rep(list(4:9), length(OFFS)),
       w = lapply(seq_along(OFFS), function(i) if (ok[i]) pct(att[r[at[i]], ]) else NULL))
})
jsonlite::write_json(list(schema_version = SCHEMA, model = SEQ_MODEL, offsets = range(OFFS),
                          generated = format(Sys.time(), "%Y-%m-%d %H:%M"), possessions = split(att_screens, P$poss)),
                     file.path(data_dir, "coverage_attention.json"), auto_unbox = TRUE, null = "null")
cat("Wrote coverage_attention.json\n")
