## ═════════════════════════════════════════════════════════════════════════════
# Screen-set channels measured from where the screen was set (owner, 2026-11-30).
# Used by 01_inputs/10_screen_spot_cache.R (the cache) and 02_models/03_test_past_only_episodes.R
#   (rebuilt from the raw bundle).
#
# SkillCorner's pick frame (offset 0) is taken as when the screen was set.
# The screen spot is the screener's position at it (his last tracked position before it if he is untracked then).
# Added per player and stored frame:
#   screen_set        1 from the pick frame on, else 0
#   lvl_s             level from the spot after the screen, level from the screener before it (equal at the pick frame)
#   lvl_v_s           how fast lvl_s changes (ft/s, over the trailing velocity span)
#   rel_sx, rel_sy    position from the spot after the screen, from the screener before it
#   lvl_max, lvl_min  highest and lowest lvl_s since the pick frame after the screen, the current level before it
#   lvl_h             distance from the hoop minus the handler's, every frame
#   to_p_*            on the two screen defender rows, the to_s_* pair channels with the spot in place of the screener
#                       after the screen (x, y, d, vx, vy, close, ok), a copy of to_s_* before it
# and lvl_hold is frozen at its pick-frame value from then on.
# A value at a frame reads only that frame, earlier frames and the pick frame when it is not later,
#   so before the screen nothing depends on where the screen will be.
## ═════════════════════════════════════════════════════════════════════════════

SPOT_VERSION <- "screen spot v1 (2026-11-30): pick frame = screen set, spot = screener at it, lvl_s rel_s lvl_v_s lvl_max lvl_min lvl_h to_p_*, lvl_hold frozen"
SPOT_FEATS <- c("screen_set", "lvl_s", "lvl_v_s", "rel_sx", "rel_sy", "lvl_max", "lvl_min", "lvl_h",
                paste0("to_p_", c(PAIR_STEMS, "ok")))
SPOT_FLIP <- c("rel_sy", "to_p_y", "to_p_vy")
SPOT_MASKED <- setNames(rep("to_p_ok", 6), paste0("to_p_", PAIR_STEMS))

#' Add the screen-set channels to a stored history `base` [screens, frames, 10, features] (with x, y, vx, vy, present,
#'   lvl, lvl_v, lvl_hold, rel_x, rel_y and the to_s_* pair channels) whose frames are `base_offs` from the pick frame,
#'   velocities taken over `vlag` frames.
#' Returns list(base, spot) with base [.., features + SPOT_FEATS].
spot_channels <- function(base, base_offs, vlag) {
  stopifnot(!any(SPOT_FEATS %in% dimnames(base)[[4]]), 0L %in% base_offs)
  ns <- dim(base)[1]
  b0 <- match(0L, base_offs)
  after <- base_offs >= 0L
  dt <- vlag / FPS
  g <- function(f) base[, , , f, drop = FALSE][, , , 1]
  dims <- dim(base)[1:3]
  shape <- function(v) array(v, dims)
  X <- shape(g("x"))
  Y <- shape(g("y"))
  VX <- shape(g("vx"))
  VY <- shape(g("vy"))
  PRES <- shape(g("present")) == 1
  HD <- hoop_dist(X, Y)
  # The spot · the screener (row 2) at the pick frame, else his last tracked position before it.
  spot_x <- spot_y <- rep(NA_real_, ns)
  for (b in seq_len(b0)) {
    ok <- PRES[, b, 2]
    spot_x[ok] <- X[ok, b, 2]
    spot_y[ok] <- Y[ok, b, 2]
  }
  has_spot <- !is.na(spot_x)
  SX <- shape(spot_x)
  SY <- shape(spot_y)
  spot_hd <- shape(hoop_dist(spot_x, spot_y))
  use <- shape(rep(after, each = ns)) & shape(has_spot) & PRES
  zero_absent <- function(v) {
    v <- shape(v)
    v[!PRES | is.na(v)] <- 0
    v
  }
  pick <- function(a, b) shape(ifelse(use, a, b))
  lvl <- shape(g("lvl"))
  screen_set <- zero_absent(shape(as.numeric(rep(after, each = ns))))
  lvl_s <- zero_absent(pick(HD - spot_hd, lvl))
  hd_prev <- hoop_dist(X - VX * dt, Y - VY * dt)
  lvl_v_s <- zero_absent(pick((HD - hd_prev) / dt, shape(g("lvl_v"))))
  rel_sx <- zero_absent(pick(X - SX, shape(g("rel_x"))))
  rel_sy <- zero_absent(pick(Y - SY, shape(g("rel_y"))))
  # Running highest and lowest lvl_s since the pick frame, forward in time over tracked frames.
  lvl_max <- lvl_min <- lvl
  run_max <- run_min <- matrix(NA_real_, ns, 10L)
  for (b in which(after)) {
    u <- matrix(use[, b, ], ns, 10L)
    v <- matrix(lvl_s[, b, ], ns, 10L)
    run_max[u] <- pmax(run_max[u], v[u], na.rm = TRUE)
    run_min[u] <- pmin(run_min[u], v[u], na.rm = TRUE)
    m <- matrix(lvl_max[, b, ], ns, 10L)
    n <- matrix(lvl_min[, b, ], ns, 10L)
    m[u] <- run_max[u]
    n[u] <- run_min[u]
    lvl_max[, b, ] <- m
    lvl_min[, b, ] <- n
  }
  lvl_max <- zero_absent(lvl_max)
  lvl_min <- zero_absent(lvl_min)
  # Depth against the handler (row 1), when both are tracked.
  lvl_h <- HD - shape(HD[, , 1])
  lvl_h[!(PRES & shape(PRES[, , 1]))] <- 0
  lvl_h <- zero_absent(lvl_h)
  # Level hold frozen at its pick-frame value from then on.
  hold <- shape(g("lvl_hold"))
  h0 <- matrix(hold[, b0, ], ns, 10L)
  for (b in which(after)) {
    h <- matrix(hold[, b, ], ns, 10L)
    p <- matrix(PRES[, b, ], ns, 10L)
    h[p] <- h0[p]
    hold[, b, ] <- h
  }
  hold <- zero_absent(hold)
  # Spot pair channels on the defender rows (3, 4), the spot standing still, with pair_channels()'s formulas.
  to_p <- array(0, c(dims, 7L), dimnames = list(NULL, NULL, NULL, paste0("to_p_", c(PAIR_STEMS, "ok"))))
  for (r in 3:4) {
    u <- use[, , r, drop = FALSE]
    px <- SX[, , r, drop = FALSE] - X[, , r, drop = FALSE]
    py <- SY[, , r, drop = FALSE] - Y[, , r, drop = FALSE]
    rvx <- -VX[, , r, drop = FALSE]
    rvy <- -VY[, , r, drop = FALSE]
    d <- sqrt(px^2 + py^2)
    d1 <- sqrt((px - rvx * dt)^2 + (py - rvy * dt)^2)
    vals <- list(x = px, y = py, d = d, vx = rvx, vy = rvy, close = (d1 - d) / dt)
    ok <- ifelse(u, 1, base[, , r, "to_s_ok", drop = FALSE])
    for (s in PAIR_STEMS) {
      v <- ifelse(u, vals[[s]], base[, , r, paste0("to_s_", s), drop = FALSE])
      v[is.na(v) | ok == 0] <- 0
      to_p[, , r, paste0("to_p_", s)] <- v
    }
    to_p[, , r, "to_p_ok"] <- ok
  }
  new <- c(list(screen_set = screen_set, lvl_s = lvl_s, lvl_v_s = lvl_v_s, rel_sx = rel_sx, rel_sy = rel_sy,
                lvl_max = lvl_max, lvl_min = lvl_min, lvl_h = lvl_h),
           lapply(setNames(nm = dimnames(to_p)[[4]]), function(f) to_p[, , , f, drop = FALSE]))
  stopifnot(identical(names(new), SPOT_FEATS))
  base[, , , "lvl_hold"] <- hold
  feats <- c(dimnames(base)[[4]], SPOT_FEATS)
  out <- array(c(base, unlist(lapply(new, as.vector), use.names = FALSE)), c(dims, length(feats)),
               dimnames = list(NULL, NULL, NULL, feats))
  list(base = out, spot = data.table(spot_x = spot_x, spot_y = spot_y, screener_tracked_at_pick = PRES[, b0, 2]))
}
