## ═════════════════════════════════════════════════════════════════════════════
# Screen coverage, 04_site/03: the Scout view's screen table (coverage product plan Phase 7, 2026-11-28).
#   Rscript screen_coverage/01_scripts/04_site/03_export_scout.R
#
# Writes web/public/data/coverage_scout.json, read by the site's Screen Coverage > Scout tab
#   (web/src/components/CoverageScout.svelte, web/src/lib/scout.ts).
# One row per five-coverage screen (1,496), counted per screen and never per frame:
#   context    game, quarter, game and shot clock at the pick frame, defense and offense, transition,
#                the screen's location type and court region, whether it was a handoff-pick,
#                the chance's tracking quality index
#   players    ball handler, screener and both defenders, with names and each one's guard, wing or big group
#                (the groups the live model reads, refitted without the screen's game,
#                02_cache/episodes_v2/positions.rds)
#   forecast   the live model's held-out forecast at six fixed moments (-2, -1, -0.4, 0,
#                +0.4 and +1 s from the pick frame), in tenths of a percent, with each moment's status (eligible,
#                or why there is none).
#              A moment is read at its own frame only: never the best value over the play
#   tracking   the share of frames with a forecast from -2 s to the screen's stop (or +1.5 s), and the stop itself
#   recorded   SkillCorner's coverage for the whole screen, kept in its own field
# and, per game and defense, the screens the model does not read: coverages outside the five (ice, blitz,
#   none) and five-coverage screens left out for tracking, so the tab can show the scope honestly.
## ═════════════════════════════════════════════════════════════════════════════

# Repository root, three folders above this script
source_root <- function() {
  args <- commandArgs(FALSE)
  script <- sub("^--file=", "", grep("^--file=", args, value = TRUE))
  normalizePath(file.path(dirname(normalizePath(script)), "..", "..", ".."), winslash = "/")
}
root <- source_root()

# Helpers and folders
source(file.path(root, "screen_coverage", "01_scripts", "R", "predictions.R"))
source(file.path(root, "screen_coverage", "01_scripts", "R", "past_only.R"))
source(file.path(root, "screen_coverage", "01_scripts", "R", "episode_eligibility.R"))
cache_dir <- file.path(root, "screen_coverage", "02_cache")
ep_dir <- file.path(cache_dir, "episodes_v2")
data_dir <- file.path(root, "web", "public", "data")

# File version, release, horizons, status codes and position groups
SCHEMA <- 1L
RELEASE <- LIVE_RELEASE
HORIZONS <- c(-50L, -25L, -10L, 0L, 10L, 25L)
STATUS <- c("eligible", "short_history", "players_missing", "other_possession", "after_stop")
GROUPS <- c("guard", "wing", "big")





## ═════════════════════════════════════════════════════════════════════════════
## 01 - FORECASTS AT THE HORIZONS AND TRACKING ---------------------------------
## ═════════════════════════════════════════════════════════════════════════════

# Episode screens, rows and coverages
RW <- readRDS(file.path(ep_dir, "rows.rds"))
P <- RW$P
X <- RW$X
calls <- RW$calls
games <- sort(unique(P$game_id))

# The live forecasts on the episode rows
prob <- matrix(NA_real_, nrow(X), length(calls))
for (g in games) {
  e <- readRDS(file.path(cache_dir, "tf", sprintf("seqheads_%d.rds", g)))$episodes
  if (is.null(e)) stop("The live fold for game ", g, " has no episode forecasts: run 02_models/05_promote_prior.R")
  stopifnot(identical(e$screen_ids, P$id), all(X$game_id[e$rows] == g))
  prob[e$rows, ] <- e$prob
}
stopifnot(!anyNA(prob[X$eligible, ]))

E <- readRDS(file.path(cache_dir, "eligibility_rows.rds"))
stopifnot(identical(E$rules, EPISODE_RULES))
ER <- E$rows[id %in% P$id & off %in% DOMAIN_START:WINDOW_END, .(id, off, reason)]
stopifnot(all(HORIZONS %in% ER$off), all(ER$reason %in% STATUS))

# Status and forecast at each horizon (a row's own frame), tenths of a percent.
H <- ER[off %in% HORIZONS]
H[, xr := match(paste(id, off), paste(X$id, X$off))]
stopifnot(all(!is.na(H$xr[H$reason == "eligible"])), all(X$eligible[H$xr[H$reason == "eligible"]]))
tenths <- function(v) as.integer(round(1000 * v))

# Tracking: frames with a forecast among the frames before the stop.
avail <- ER[, .(n_elig = sum(reason == "eligible"), n_run = sum(reason != "after_stop")), by = id]
ps <- fread(file.path(root, "screen_coverage", "03_outputs", "timing_audit", "per_screen.csv"))[id %in% P$id]
stopifnot(nrow(ps) == nrow(P), nrow(avail) == nrow(P))

# Position groups: the held-out fold of each screen's game, token rows 1-4 (handler, screener, their defenders).
po <- readRDS(file.path(ep_dir, "positions.rds"))
stopifnot(identical(po$screen_ids, P$id), identical(po$cols, c("p_guard", "p_wing", "p_big")))

# Most likely group of each screen player
grp <- matrix(NA_character_, nrow(P), 4L)
for (g in games) {
  k <- which(P$game_id == g)
  ph <- po$pos_hard[[as.character(g)]]
  for (j in 1:4) grp[k, j] <- GROUPS[max.col(ph[k, j, ], ties.method = "first")]
}
stopifnot(!anyNA(grp))





## ═════════════════════════════════════════════════════════════════════════════
## 02 - CONTEXT FROM THE GAME FILES --------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

M <- as.data.table(jsonlite::fromJSON(file.path(root, "data", "matches.json"), flatten = TRUE))
teams <- unique(rbind(M[, .(id = home_team.id, name = home_team.name)], M[, .(id = away_team.id, name = away_team.name)]))
game_tab <- M[, .(id, date = substr(date_time, 1, 10), home = home_team.id, away = away_team.id, home_score, away_score)]

# Each pick's location, clocks, teams and transition from the event file and the bundle
ctx <- rbindlist(lapply(games, function(g) {
  B <- readRDS(file.path(root, "web", "cache", "explore", sprintf("bundle_%d.rds", g)))
  ev <- as.data.table(jsonlite::fromJSON(file.path(root, "data", "matches", g, paste0(g, "_dynamic_events.json")))$picks)
  p <- B$picks[kind == "pick", .(id, chance, cov, scov)]
  p[ev, on = "id", `:=`(loc = i.locationType, region = i.region, sc = i.shotClock, gc = i.gameClock, handoff = i.handoffPick,
                        def = i.defTeamId, off = i.offTeamId, period = i.period)]
  p[B$ch, on = "chance", `:=`(transition = i.transition, q = i.q)]
  p[, `:=`(game = g, call = fifelse(cov %in% c("switch", "ice", "blitz"), cov, paste(cov, scov, sep = " + ")))]
  p
}))

# In screen order, checked against the episode table
stopifnot(all(P$id %in% ctx$id))
C <- ctx[match(P$id, ctx$id)]
stopifnot(identical(C$call, P$call), identical(as.integer(C$def), P$def_team))

# The screens the model does not read, per game and defense.
ctx[, scope := fifelse(id %in% P$id, "read", fifelse(call %in% calls, "left_out", "outside"))]
outside <- ctx[scope != "read", .N, by = .(game, def, scope, call)][order(game, def, scope, call)]





## ═════════════════════════════════════════════════════════════════════════════
## 03 - WRITE ------------------------------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

hz <- split(H, H$id)
# One entry per screen
rows <- lapply(seq_len(nrow(P)), function(k) {
  sid <- P$id[k]
  h <- hz[[sid]][match(HORIZONS, off)]
  ok <- h$reason == "eligible"

  # Forecasts at the horizons, the share of frames read, and the stop
  fc <- lapply(seq_along(HORIZONS), function(i) if (ok[i]) tenths(prob[h$xr[i], ]) else NULL)
  a <- avail[match(sid, avail$id)]
  s <- ps[match(sid, ps$id)]

  # Context, players, forecasts and the recorded coverage
  list(id = sid, poss = P$poss[k], game = P$game_id[k], period = P$period[k], f0 = P$f0[k],
       gc = round(C$gc[k], 1), sc = if (is.na(C$sc[k])) NULL else round(C$sc[k], 1),
       def = P$def_team[k], off = as.integer(C$off[k]), transition = isTRUE(C$transition[k]),
       loc = C$loc[k], region = C$region[k], handoff = isTRUE(C$handoff[k]), q = C$q[k],
       h = P$H[k], s = P$S[k], bd = P$BD[k], sd = P$SD[k],
       names = c(P$h_name[k], P$s_name[k], P$bd_name[k], P$sd_name[k]), groups = grp[k, ],
       status = match(h$reason, STATUS) - 1L, forecast = fc,
       avail = round(a$n_elig / max(1L, a$n_run), 3),
       stop = if (is.na(s$stop_t)) NULL else list(t = s$stop_t, kind = s$stop_kind),
       recorded = P$call[k])
})
# Rounding check: each forecast's tenths sum to 1000 within the rounding of five numbers.
sums <- unlist(lapply(rows, function(r) vapply(r$forecast, function(v) if (is.null(v)) NA_real_ else sum(v), 0)))
stopifnot(all(abs(sums[!is.na(sums)] - 1000) <= 3))

# Write
jsonlite::write_json(list(schema_version = SCHEMA, model = SEQ_MODEL, release = RELEASE, calls = calls,
                          horizons = HORIZONS / FPS, status_codes = STATUS, groups = GROUPS,
                          held_out = "each game forecast by the networks trained without it",
                          teams = teams, games = game_tab, outside = outside,
                          generated = format(Sys.time(), "%Y-%m-%d %H:%M"), screens = rows),
                     file.path(data_dir, "coverage_scout.json"), auto_unbox = TRUE, na = "null", null = "null", digits = NA)

# Report
cat(sprintf("Wrote coverage_scout.json (schema %d): %d screens, %d not read (%d outside the five, %d left out)\n", SCHEMA,
            length(rows), sum(outside$N), sum(outside[scope == "outside"]$N), sum(outside[scope == "left_out"]$N)))
print(table(factor(unlist(lapply(rows, function(r) r$status[4])), 0:4, STATUS)))
