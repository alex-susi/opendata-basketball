# The one-moment logistic baseline's inputs (owner, 2026-12-05; 02_models/01_logistic_nohist.R).
#
# The live transformer's own inputs at the prediction frame only, laid out as one row of numbers per prediction:
#   players   every player's measures at the frame, in fixed slots: handler, screener, the handler's defender,
#               the screener's defender, then the other three attackers and the other three defenders,
#               each trio ordered by distance to the screener at the frame (absent players last).
#             Speeds and speed changes are the trailing ones the live model reads (over the last 0.08 s,
#               and against 0.16 s earlier)
#   pairs     the two screen defenders' pair measures (to the handler,
#               the screener and the screen spot) with their present flags
#   screen    screen set (0 / 1), and the context the transformer reads: time to act,
#               the five log in-game tendencies and closeness
#   switch    the four screen players' position groups (guard, wing, big as 0 / 1)
# Left out, as in the one-moment transformer (02_models/02_train_transformer.R --history=none): turn
#   (dropped from the live model on 2026-11-29), level hold, highest and lowest level since the screen,
#   and the closest-approach memory, which all summarise earlier frames.

LOGIT_VERSION <- "one-moment logistic v1 (2026-12-05): live inputs at the frame, off-ball trios by distance to the screener, ridge multinomial, penalty on the validation game"
LOGIT_DROP <- c("turn", "lvl_hold", "lvl_max", "lvl_min")
LOGIT_CTX <- c("tta_now", paste0("lsf_", 1:5), "closeness")
LOGIT_SLOTS <- c("h", "s", "bd", "sd", "o1", "o2", "o3", "d1", "d2", "d3")

#' Design matrix [rows, inputs] from one-moment histories `h` [rows, 10, 1, features] (feature names `feats`, as stored,
#'   NOT mirrored), the context `ctx` [rows, LOGIT_CTX] and the switch-part groups `sw` [rows, 12].
#' `flip` names the mirrored features.
#' Returns list(turned, flip_cols, absent, pair_ok) where turned is the design as stored,
#'   flip_cols the columns that change sign when the court is mirrored, absent a [rows,
#'   10] flag per slot and pair_ok the pair columns' present flags by column (for zeroing after standardising).
logistic_design <- function(h, feats, ctx, sw, flip) {
  stopifnot(length(dim(h)) == 4L, dim(h)[3] == 1L, identical(dim(h)[4], length(feats)), all(LOGIT_CTX %in% colnames(ctx)))
  n <- dim(h)[1]
  A <- array(h[, , 1, ], c(n, 10L, length(feats)), dimnames = list(NULL, NULL, feats))
  is_pair <- grepl("^to_[hsp]_", feats)
  pfeat <- setdiff(feats[!is_pair], c(LOGIT_DROP, "screen_set"))
  qfeat <- setdiff(feats[is_pair], LOGIT_DROP)
  # The other six in each trio, ordered by distance to the screener at the frame (absent players last).
  d <- matrix(sqrt(A[, , "rel_x"]^2 + A[, , "rel_y"]^2), n)
  d[matrix(A[, , "present"], n) != 1] <- Inf
  ord <- function(cols) {
    o <- t(apply(d[, cols, drop = FALSE], 1, order, decreasing = FALSE))
    matrix(cols[o], n)
  }
  slot <- cbind(matrix(1:4, n, 4, byrow = TRUE), ord(5:7), ord(8:10))
  ri <- rep(seq_len(n), 10L)
  cols <- list()
  for (f in pfeat) {
    v <- matrix(A[cbind(ri, as.vector(slot), match(f, feats))], n)
    colnames(v) <- paste(LOGIT_SLOTS, f, sep = ".")
    cols[[f]] <- v
  }
  for (f in qfeat) {
    v <- matrix(A[, 3:4, f], n)
    colnames(v) <- paste(c("bd", "sd"), f, sep = ".")
    cols[[f]] <- v
  }
  present <- matrix(A[cbind(ri, as.vector(slot), match("present", feats))], n)
  D <- cbind(do.call(cbind, cols), screen.screen_set = A[, 1, "screen_set"],
             as.matrix(ctx[, LOGIT_CTX, drop = FALSE]), sw)
  colnames(D)[(ncol(D) - ncol(sw) - length(LOGIT_CTX) + 1):(ncol(D) - ncol(sw))] <- paste0("screen.", LOGIT_CTX)
  colnames(D)[(ncol(D) - ncol(sw) + 1):ncol(D)] <- paste0("switch.", colnames(sw))
  fcols <- c(as.vector(outer(LOGIT_SLOTS, intersect(pfeat, flip), paste, sep = ".")),
             as.vector(outer(c("bd", "sd"), intersect(qfeat, flip), paste, sep = ".")))
  ok_of <- function(cn) {
    m <- regmatches(cn, regexec("^(bd|sd)[.](to_[hsp])_", cn))[[1]]
    if (length(m)) paste0(m[2], ".", m[3], "_ok") else NA_character_
  }
  measures <- colnames(D)[!grepl("_ok$", colnames(D))]
  pair_ok <- vapply(measures, ok_of, "")
  list(turned = D, flip_cols = fcols, absent = present != 1, pair_ok = pair_ok[!is.na(pair_ok)])
}

#' Which player slot (1-10) each design column belongs to, NA for screen and switch columns.
logistic_slot_of <- function(cn) match(sub("[.].*$", "", cn), LOGIT_SLOTS)

#' The design as the mirror rule reads it: flip columns negated on rows where the screener's raw y is below 0.
logistic_mirror_rule <- function(D, flip_cols, scr_y) {
  neg <- scr_y < 0
  D[neg, flip_cols] <- -D[neg, flip_cols]
  D
}

#' Standardise a design with means and spreads from training rows `tr`:
#'   flip columns keep mean 0 so their sign survives mirroring, flags (present, ok, screen set, groups) stay 0 / 1,
#'   an absent player's columns and a missing pair's columns are set to 0 after scaling.
#' Returns list(mu, sdv, keep) where keep drops columns constant in training.
logistic_scaler <- function(D, tr, flip_cols) {
  flags <- grepl("[.](present|screen_set)$|_ok$|^switch[.]", colnames(D))
  mu <- colMeans(D[tr, , drop = FALSE])
  sdv <- apply(D[tr, , drop = FALSE], 2, sd)
  mu[colnames(D) %in% flip_cols | flags] <- 0
  sdv[flags] <- 1
  keep <- sdv > 1e-8
  sdv[!keep] <- 1
  list(mu = mu, sdv = sdv, keep = keep)
}
logistic_scale <- function(D, sc, absent, pair_ok) {
  Z <- sweep(sweep(D, 2, sc$mu, `-`), 2, sc$sdv, `/`)
  sl <- logistic_slot_of(colnames(Z))
  flags <- grepl("[.]present$", colnames(Z))
  for (s in 1:10) {
    j <- which(sl == s & !flags)
    if (length(j)) Z[absent[, s], j] <- 0
  }
  for (cn in names(pair_ok)) Z[D[, pair_ok[[cn]]] != 1, cn] <- 0
  Z[, sc$keep, drop = FALSE]
}
