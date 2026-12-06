# The time-aware screen-coverage transformer with two linked heads.
#
# Input: for each of the ten players, nine steps of history (now, 0.2 s ago, ..., 1.6 s ago),
#   each step a row of movement features (01_inputs/02_build_sequences.R).
# Two kinds of attention, both the hand-written layer from the kickout exercise
#   (kickout_transformer/01_scripts/R/transformer.R):
#   1. along time, within each player: his "now" row attends to his own last 1.6 s (speeding up, turning,
#        sliding below the screener, how long he has held a level)
#   2. across players: the ten "now" rows, each already carrying its player's recent past, attend to each other
# The four screen players' rows are then combined with the context (time to act, the defense's earlier calls, closeness,
#   and the memory of contact) and turned into three numbers:
#   switch        P(Switch)
#   under         P(Under | No Switch), the ball defender going under (vs over)
#   show          P(Show | No Switch), the big showing (vs drop)
# The five joint calls follow: over + show = (1 - p_switch) x (1 - p_under) x p_show, and so on; switch = p_switch.
# So the two defenders' calls share the switch decision and "under + show" is estimated from every under and every show.

suppressPackageStartupMessages(library(torch))
source(file.path(root, "kickout_transformer", "01_scripts", "R", "transformer.R"))     # attention_layer(); needs `root`

ROLE_OF_ROW <- c(1L, 2L, 3L, 4L, 5L, 5L, 5L, 6L, 6L, 6L)   # handler, screener, their defenders, other O, other D

# initialize: embeddings for features, history step and role; attention along time and across players; the head.
# n_sw > 0 (switch-head experiment, 2026-11-19): the head is split in two,
#   a switch part that also reads n_sw extra inputs (the screen players' positions) and a coverage part
#   (under | not switch, show | not switch) that does not.
# With n_sw = 0 the model is built exactly as before (one shared head),
#   so the live model is unchanged. split = TRUE with n_sw = 0 (the control, 2026-11-19):
#   the same two parts with no extra inputs, so the split itself can be judged apart from the positions.
#
# Phase 6 experiments (coverage product plan, 2026-11-27).
# Both default off, so every earlier network builds and runs exactly as before.
# dep_show = TRUE (B4): the coverage part gives two show numbers, show | over and show | under, instead of one,
#   so the big's show or drop can depend on the guard's over or under.
# Both start as copies of the same weights, so before training the five probabilities equal the one-show model's.
# Logits become [B, 4]: switch, under, show | over, show | under (joint_logp reads either shape). order = "space_first"
#   (B5): at each of the nine history steps the ten players attend to each other first
#   (the same player layers at every step), then each player's interaction-aware history is read along time.
# Same layers, same sizes, same readout.
# The attention returned is the last player layer's at the current step.
seq_heads_transformer <- nn_module(initialize = function(n_feat, n_ctx, n_steps = 9L, d_model = 32, n_heads = 4, n_time_layers = 1L,
                                                         n_player_layers = 2L, d_ff = 64, dropout = 0.2, n_sw = 0L, split = n_sw > 0,
                                                         dep_show = FALSE, order = "time_first") {
                                     stopifnot(order %in% c("time_first", "space_first"), !dep_show || split)
                                     self$embed <- nn_linear(n_feat, d_model)
                                     self$step_emb <- nn_embedding(n_steps, d_model)
                                     self$role_emb <- nn_embedding(6L, d_model)
                                     self$time_layers <- nn_module_list(lapply(seq_len(n_time_layers), function(i) attention_layer(d_model, n_heads, d_ff, dropout)))
                                     self$player_layers <- nn_module_list(lapply(seq_len(n_player_layers), function(i) attention_layer(d_model, n_heads, d_ff, dropout)))
                                     self$norm <- nn_layer_norm(d_model)
                                     if (split) {
                                       self$sw_head <- nn_sequential(nn_linear(4 * d_model + n_ctx + n_sw, 64), nn_relu(), nn_dropout(dropout), nn_linear(64, 1))
                                       self$cov_head <- nn_sequential(nn_linear(4 * d_model + n_ctx, 64), nn_relu(), nn_dropout(dropout), nn_linear(64, if (dep_show) 3 else 2))
                                       # B4: show | under starts as an exact copy of show | over.
                                       if (dep_show) with_no_grad({
                                         self$cov_head[[4]]$weight[3, ]$copy_(self$cov_head[[4]]$weight[2, ])
                                         self$cov_head[[4]]$bias[3]$copy_(self$cov_head[[4]]$bias[2])
                                       })
                                     } else {
                                       self$head <- nn_sequential(nn_linear(4 * d_model + n_ctx, 64), nn_relu(), nn_dropout(dropout), nn_linear(64, 3))
                                     }
                                     self$n_sw <- n_sw
                                     self$split <- split
                                     self$steps <- n_steps
                                     self$dep_show <- dep_show
                                     self$order <- order
                                   },
                                   # x: [B, 10 players, 9 steps, n_feat] (step 1 = now); ctx: [B, n_ctx]; sw: [B,
                                   #   n_sw] or NULL
                                   forward = function(x, ctx, sw = NULL, return_attention = FALSE) {
                                     B <- x$size(1)
                                     Pn <- x$size(2)
                                     Tn <- x$size(3)
                                     # Each (player, step) row:
                                     #   its features plus embeddings of the step and of the player's role.
                                     h <- self$embed(x) + self$step_emb(torch_tensor(seq_len(Tn), dtype = torch_long()))$view(c(1, 1, Tn, -1))
                                     h <- h + self$role_emb(torch_tensor(ROLE_OF_ROW, dtype = torch_long()))$view(c(1, Pn, 1, -1))
                                     ws <- list()
                                     if (identical(self$order, "space_first")) {
                                       # B5 · across the ten players at every step (shared layers), then along time.
                                       d <- h$size(4)
                                       h <- h$permute(c(1, 3, 2, 4))$reshape(c(B * Tn, Pn, d))
                                       for (i in seq_along(self$player_layers)) {
                                         o <- self$player_layers[[i]](h)
                                         h <- o$x
                                         ws[[i]] <- o$w$view(c(B, Tn, o$w$size(2), Pn, Pn))[, 1, , , ]
                                       }
                                       h <- h$reshape(c(B, Tn, Pn, d))$permute(c(1, 3, 2, 4))$reshape(c(B * Pn, Tn, d))
                                       for (i in seq_along(self$time_layers)) h <- self$time_layers[[i]](h)$x
                                       h <- h[, 1, ]$reshape(c(B, Pn, -1))
                                     } else {
                                       # Attention along time, one player at a time.
                                       h <- h$reshape(c(B * Pn, Tn, -1))
                                       for (i in seq_along(self$time_layers)) h <- self$time_layers[[i]](h)$x
                                       h <- h[, 1, ]$reshape(c(B, Pn, -1))                       # each player's "now" row, after looking back
                                       # Attention across the ten players.
                                       for (i in seq_along(self$player_layers)) {
                                         o <- self$player_layers[[i]](h)
                                         h <- o$x
                                         ws[[i]] <- o$w
                                       }
                                     }
                                     rows <- self$norm(h)[, 1:4, ]$flatten(start_dim = 2)
                                     read <- torch_cat(list(rows, ctx), dim = 2)
                                     # Split when built so (or, for networks saved before `split` existed,
                                     #   when n_sw > 0).
                                     is_split <- isTRUE(self$split) || (!is.null(self$n_sw) && self$n_sw > 0)
                                     logits <- if (!is_split) self$head(read) else {
                                       # Switch from the shared read plus any positions;
                                       #   under and show from the shared read only.
                                       sw_in <- if (!is.null(self$n_sw) && self$n_sw > 0) torch_cat(list(read, sw), dim = 2) else read
                                       torch_cat(list(self$sw_head(sw_in), self$cov_head(read)), dim = 2)
                                     }                                                          # [B, 3]: switch, under, show
                                     if (return_attention) list(logits = logits, attention = ws) else logits
                                   })

#' Standardised history tensor from a raw history array h [rows, 10, steps, features] and a fold's `norm` (mu, sdv;
#'   for the lane experiment also feats and masked = c(channel = flag)): (h - mu) / sdv,
#'   then each masked channel is set to 0 wherever its flag is 0.
#' Without masks this is exactly the live model's (h - mu) / sdv.
standardise_history <- function(h, norm) {
  xt <- (torch_tensor(h) - torch_tensor(norm$mu)) / torch_tensor(norm$sdv)
  if (length(norm$masked)) {
    m <- array(1, dim(h))
    for (f in names(norm$masked)) m[, , , match(f, norm$feats)] <- h[, , , match(norm$masked[[f]], norm$feats)]
    xt <- xt * torch_tensor(m)
  }
  xt
}

#' Log P(Joint Call) for each of the five joint calls (over + show, over + drop, under + drop, under + show, switch).
#' With four logits (B4) the show number is show | over for the two over coverages and show | under for the two under.
joint_logp <- function(logits) {
  ls <- nnf_logsigmoid(logits[, 1])
  lns <- nnf_logsigmoid(-logits[, 1])
  lu <- nnf_logsigmoid(logits[, 2])
  lo <- nnf_logsigmoid(-logits[, 2])
  lsh <- nnf_logsigmoid(logits[, 3])
  lsf <- nnf_logsigmoid(-logits[, 3])
  if (logits$size(2) == 4) {
    lsh_u <- nnf_logsigmoid(logits[, 4])
    lsf_u <- nnf_logsigmoid(-logits[, 4])
    return(torch_stack(list(lns + lo + lsh, lns + lo + lsf, lns + lu + lsf_u, lns + lu + lsh_u, ls), dim = 2))
  }
  torch_stack(list(lns + lo + lsh, lns + lo + lsf, lns + lu + lsf, lns + lu + lsh, ls), dim = 2)
}
