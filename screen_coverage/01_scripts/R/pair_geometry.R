## ═════════════════════════════════════════════════════════════════════════════
# Pair relationships for the B2 experiment (coverage product plan, Phase 6, 2026-11-27).
#
# The four assignments of a ball screen, measured at every stored history frame and attached to the two defender rows
#   (BD = the handler's original defender, row 3 · SD = the screener's original defender, row 4).
# Each defender row gets its relationship to the handler (to_h_*) and to the screener (to_s_*):
#   x, y      the attacker's position minus the defender's (ft). y is mirrored with the rest of the history
#   d         their distance (ft)
#   vx, vy    the attacker's velocity minus the defender's over the last 0.2 s (ft/s). vy is mirrored
#   close     how fast the distance is shrinking over the last 0.2 s (ft/s).
#             Positive means closing, for every pair
#   ok        1 when both players are present at the frame (positions now, 0.2 s and 0.4 s earlier), else 0.
#             Every other channel of the pair is 0 when ok is 0
# The other eight rows get zeros with ok = 0.
# Built from the stored history (x, y, vx, vy, present at the same frame),
#   so nothing at a frame depends on a later frame.
# The position 0.2 s earlier is x - vx * 0.2 exactly, since vx is that difference over 0.2 s.
#
# A measured relationship is geometry.
# It is no matchup label and no proof of who guards whom.
## ═════════════════════════════════════════════════════════════════════════════

PAIR_VERSION <- "pairs v1 (2026-11-27): to_h / to_s on rows 3-4, x y d vx vy close ok, 0.2 s step"
PAIR_STEMS <- c("x", "y", "d", "vx", "vy", "close")
PAIR_FEATS <- c(paste0("to_h_", c(PAIR_STEMS, "ok")), paste0("to_s_", c(PAIR_STEMS, "ok")))
PAIR_FLIP <- c("to_h_y", "to_h_vy", "to_s_y", "to_s_vy")
PAIR_MASKED <- c(setNames(rep("to_h_ok", 6), paste0("to_h_", PAIR_STEMS)), setNames(rep("to_s_ok", 6), paste0("to_s_", PAIR_STEMS)))

#' The 14 pair channels [screens, frames, 10, 14] from a stored history `base` [screens, frames, 10, features] with x,
#'   y, vx, vy and present, its velocities taken over `step` frames at FPS (SEQ_STEP for the live step rules,
#'   TRAIL_VLAG for the trailing-motion experiment, where every "0.2 s" above reads 0.08 s).
pair_channels <- function(base, step = SEQ_STEP) {
  dt <- step / FPS
  out <- array(0, c(dim(base)[1:3], length(PAIR_FEATS)), dimnames = list(NULL, NULL, NULL, PAIR_FEATS))
  g <- function(j, f) base[, , j, f]
  for (r in 3:4) {
    for (a in 1:2) {
      pre <- if (a == 1) "to_h_" else "to_s_"
      ok <- g(a, "present") == 1 & g(r, "present") == 1
      px <- g(a, "x") - g(r, "x")
      py <- g(a, "y") - g(r, "y")
      rvx <- g(a, "vx") - g(r, "vx")
      rvy <- g(a, "vy") - g(r, "vy")
      d <- sqrt(px^2 + py^2)
      d1 <- sqrt((px - rvx * dt)^2 + (py - rvy * dt)^2)
      vals <- list(x = px, y = py, d = d, vx = rvx, vy = rvy, close = (d1 - d) / dt)
      for (s in PAIR_STEMS) {
        v <- vals[[s]]
        v[!ok] <- 0
        out[, , r, paste0(pre, s)] <- v
      }
      out[, , r, paste0(pre, "ok")] <- as.numeric(ok)
    }
  }
  out
}
