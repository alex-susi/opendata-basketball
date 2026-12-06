## ═════════════════════════════════════════════════════════════════════════════
# Screen coverage, step 54: a level memory that needs a clear move (owner, 2026-11-29).
#   Rscript screen_coverage/01_scripts/54_level_memory.R
#
# Live's level hold counts seconds on one side of the screener's level and resets to 0 the frame a player enters the
# ±0.5 ft band around it, so a 0.06 ft move can reset it (Tavares at +1.00 s on pick-184439-4-161). This builds its
# replacement, one set of constants per fold from that fold's nine other games (the held-out game never sets them):
#   01 the line · for the screener's defender, his level at the pick frame where show and drop are equally likely
#      (logistic fit, switches out). For the handler's defender, over against under. Everyone else keeps 0, the
#      screener's level
#   02 the band · a player changes side only when his level clears the line by the band. Candidates 0.5, 1, 1.5, 2,
#      3 ft. Chosen per defender as the narrowest band where under 10% of side changes reverse within 0.4 s, on his
#      frames from -3.6 s to +2 s. Other players use the handler's defender's band
#   03 the input · seconds on the current side, capped at 1.6 s, + above the line and - below, 0 until the player
#      first clears the band and while he is untracked. Built frame by frame forward, so nothing reads a later frame
# The rule was written in docs/project/coverage_experiments.md before any number was seen.
#
# Writes 02_cache/episodes_v2/level_memory.rds (read by 03_train_transformer.R --level-memory) and
# 03_outputs/level_memory/lines.csv and reversals.csv.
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
ep_dir <- file.path(root, "screen_coverage", "02_cache", "episodes_v2")
out_dir <- file.path(root, "screen_coverage", "03_outputs", "level_memory")
dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)
BANDS <- c(.5, 1, 1.5, 2, 3)
REVERSE_FRAMES <- 10L                      # 0.4 s
RARE <- .10
LM_VERSION <- "2026-11-29 line from the pick frame, band from reversals, signed, cap 1.6 s"





## ═════════════════════════════════════════════════════════════════════════════
## 01 - INPUTS AND THE LINES ---------------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

RW <- readRDS(file.path(ep_dir, "rows.rds"))
SQ <- readRDS(file.path(ep_dir, "sequences_pairs_trailing.rds"))
P <- RW$P
stopifnot(identical(SQ$screen_ids, P$id))
LVL <- SQ$base[, , , "lvl"]
PRES <- SQ$base[, , , "present"] == 1
NS <- dim(LVL)[1]
NB <- dim(LVL)[2]
B0 <- match(0L, SQ$base_offs)
GAMES <- sort(unique(P$game_id))

#' The level where two coverages are equally likely at the pick frame, from a logistic fit on the given screens.
even_line <- function(s, who, yes, no, col) {
  d <- data.table(lvl = LVL[P$idx[s], B0, who], pres = PRES[P$idx[s], B0, who], cov = P[[col]][s])[pres & cov %in% c(yes, no)]
  f <- glm(I(cov == yes) ~ lvl, data = d, family = binomial)
  list(line = unname(-coef(f)[1] / coef(f)[2]), n = nrow(d), slope = unname(coef(f)[2]))
}





## ═════════════════════════════════════════════════════════════════════════════
## 02 - THE MEMORY AND THE BANDS -----------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

#' Side state and signed seconds on that side, frame by frame forward, for screens s and players with lines `line`
#' and bands `band` (one per player). Returns list(mem [s, frames, players], change [s, frames, players]) where
#' change marks a frame whose side differs from the last known side (not a first entry).
memory <- function(s, line, band) {
  n <- length(s)
  state <- tm <- matrix(0, n, 10L)
  L <- matrix(line, n, 10L, byrow = TRUE)
  W <- matrix(band, n, 10L, byrow = TRUE)
  mem <- change <- array(0, c(n, NB, 10L))
  for (b in seq_len(NB)) {
    l <- LVL[s, b, ]
    pr <- PRES[s, b, ]
    new <- ifelse(!pr, 0, ifelse(l > L + W, 1, ifelse(l < L - W, -1, state)))
    change[, b, ] <- state != 0 & new != 0 & new != state
    tm <- ifelse(new == 0, 0, ifelse(new == state, pmin(SEQ_HOLD_CAP, tm + 1 / FPS), 0))
    state <- new
    mem[, b, ] <- new * tm
  }
  list(mem = mem, change = change)
}

#' Share of side changes for player `who` that reverse within REVERSE_FRAMES, on screens s.
reversal_share <- function(ch) {
  hit <- which(ch == 1, arr.ind = TRUE)
  if (!nrow(hit)) return(c(changes = 0, reversals = 0, share = NA_real_))
  d <- data.table(s = hit[, 1], b = hit[, 2])
  setorder(d, s, b)
  d[, nxt := shift(b, type = "lead"), by = s]
  c(changes = nrow(d), reversals = sum(d$nxt - d$b <= REVERSE_FRAMES, na.rm = TRUE),
    share = mean(!is.na(d$nxt) & d$nxt - d$b <= REVERSE_FRAMES))
}

lines <- list()
revs <- list()
channel <- list()
for (g in GAMES) {
  s <- which(P$game_id != g)
  big <- even_line(s, 4L, "show", "drop", "scov")
  grd <- even_line(s, 3L, "over", "under", "cov")
  lines[[length(lines) + 1]] <- data.table(fold = g, defender = c("handler's defender", "screener's defender"),
                                           line_ft = c(grd$line, big$line), screens = c(grd$n, big$n),
                                           slope = c(grd$slope, big$slope))
  ln <- c(0, 0, grd$line, big$line, rep(0, 6))
  # Reversal share per band for the two defenders, on the fold's nine other games.
  pick <- c(bd = NA_real_, sd = NA_real_)
  for (bw in BANDS) {
    m <- memory(P$idx[s], ln, rep(bw, 10))
    for (who in c(bd = 3L, sd = 4L)) {
      nm <- names(which(c(bd = 3L, sd = 4L) == who))
      r <- reversal_share(m$change[, , who])
      revs[[length(revs) + 1]] <- data.table(fold = g, defender = nm, band_ft = bw, changes = r[["changes"]],
                                             reversals = r[["reversals"]], share = r[["share"]])
      if (is.na(pick[[nm]]) && !is.na(r[["share"]]) && r[["share"]] < RARE) pick[[nm]] <- bw
    }
  }
  pick[is.na(pick)] <- max(BANDS)
  bands <- c(pick[["bd"]], pick[["bd"]], pick[["bd"]], pick[["sd"]], rep(pick[["bd"]], 6))
  lines[[length(lines)]][, band_ft := c(pick[["bd"]], pick[["sd"]])]
  # The input for every screen (all ten games) under this fold's constants.
  channel[[as.character(g)]] <- memory(P$idx, ln, bands)$mem
  cat(sprintf("fold %d · guard line %+.2f ft band %.1f · big line %+.2f ft band %.1f\n", g, grd$line, pick[["bd"]], big$line, pick[["sd"]]))
}
lines <- rbindlist(lines)
revs <- rbindlist(revs)
revs <- merge(revs, lines[, .(fold, defender = fifelse(defender == "handler's defender", "bd", "sd"), chosen = band_ft)],
              by = c("fold", "defender"))
revs[, chosen := band_ft == chosen]





## ═════════════════════════════════════════════════════════════════════════════
## 03 - SAVE -------------------------------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

# Channel arrays are [screens in P order, base frames, 10 players], the layout of the cached base.
stopifnot(all(P$idx == seq_len(NS)))
saveRDS(list(version = LM_VERSION, lines = lines, reversals = revs, channel = channel, screen_ids = P$id,
             base_offs = SQ$base_offs, rules = SQ$rules, episode_rules = SQ$episode_rules,
             settings = list(BANDS = BANDS, REVERSE_FRAMES = REVERSE_FRAMES, RARE = RARE, CAP = SEQ_HOLD_CAP)),
        file.path(ep_dir, "level_memory.rds"))
lines[, (c("line_ft", "slope")) := lapply(.SD, round, 3), .SDcols = c("line_ft", "slope")]
revs[, share := round(share, 4)]
fwrite(lines, file.path(out_dir, "lines.csv"))
fwrite(revs, file.path(out_dir, "reversals.csv"))
print(lines)
print(revs[, .(changes = sum(changes), share = round(sum(reversals) / sum(changes), 4), chosen_in = sum(chosen)), by = .(defender, band_ft)])
cat("\nWrote", file.path(ep_dir, "level_memory.rds"), "and", out_dir, "\n")
