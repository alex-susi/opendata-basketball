## ═════════════════════════════════════════════════════════════════════════════
# Screen coverage, 04_site/08: the README's tracking figure, one still of the Example Play.
#   Rscript screen_coverage/01_scripts/04_site/08_readme_figure.R
#
# Fall's screen for Marcos (pick-188630-1-12), from the file 04_site/06_example_play.R writes.
# Left, the half court at -0.4 s with the four screen players' last 0.8 s, the live model's history
#   (one dot every 0.2 s), and the screener's level.
# Right, the live transformer's held-out probabilities from -2 s to +1 s as each defender's three options,
#   one stacked trace per defender in the play viewer card's colours (web/src/components/CoveragePanel.svelte).
#   The shares beside each trace are at -0.4 s, the court view's moment (owner, 2026-12-16).
#
# Reads  screen_coverage/03_outputs/example_play/example_play.json
# Writes screen_coverage/03_outputs/readme/example_play.png
## ═════════════════════════════════════════════════════════════════════════════

# Packages
suppressPackageStartupMessages({
  library(data.table)
  library(jsonlite)
  library(ggplot2)
  library(patchwork)
})

# Repository root, three folders above this script
args <- commandArgs(FALSE)
script <- sub("^--file=", "", grep("^--file=", args, value = TRUE))
root <- normalizePath(file.path(dirname(normalizePath(script)), "..", "..", ".."), winslash = "/")

# Helpers and output folder
source(file.path(root, "screen_coverage", "01_scripts", "R", "window_weights.R"))
out_dir <- file.path(root, "screen_coverage", "03_outputs", "readme")
dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)

# The example play written by 04_site/06_example_play.R
EX <- fromJSON(file.path(root, "screen_coverage", "03_outputs", "example_play", "example_play.json"),
               simplifyVector = FALSE)

# Still offset and colours
STILL <- -10L
OFFENSE <- "#2a78d6"
DEFENSE <- "#d4512b"
MUTED <- "#5a6577"
INK <- "#142030"

# Each defender's options, top to bottom, in the play viewer card's colours
OPTION_COLS <- c(Over = "#2E86E8", Under = "#7CBF2E", Show = "#E0A800", Drop = "#EE5A24", Switch = "#A463E8")





## ═════════════════════════════════════════════════════════════════════════════
## 01 - PLAYERS ON THE COURT ----------------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

# Positions are in the reads pages' drawing (10 px per ft, hoop at (260, 65.7), baseline at y = 14),
#   one list per frame in base_offs, NULL where a player is not tracked.
base_offs <- unlist(EX$base_offs)
# One row per tracked player and frame
pos <- rbindlist(lapply(seq_along(EX$pos), function(o) {
  rbindlist(lapply(1:10, function(j) {
    p <- EX$pos[[o]][[j]]
    if (is.null(p)) {
      return(NULL)
    }
    data.table(off = base_offs[o], j = j, sx = p[[1]], sy = p[[2]])
  }))
}))

# Names, and attack or defense for the four screen players
pos[, name := unlist(EX$names)[j]]
pos[, side := fifelse(j %in% 1:2, "attack", fifelse(j %in% 3:4, "defense", "other"))]

# The still, and each screen player's trail over the last 0.8 s, one dot every 0.2 s.
now <- pos[off == STILL]
trail <- pos[j <= 4 & off < STILL & off >= STILL - 20L & (STILL - off) %% 5L == 0L]
stopifnot(nrow(now) == 10L, nrow(trail) == 16L)

# The screener's level: a circle around the hoop at his distance from it at the still.
offs <- unlist(EX$offs)
lvl_r <- 10 * EX$inputs$hoop_dist[[match(STILL, offs)]][[2]]
arc <- data.table(a = seq(0, pi, length.out = 181))
arc[, `:=`(sx = 260 + lvl_r * cos(a), sy = 65.7 + lvl_r * sin(a))]
# Name labels set beside each screen player, clear of the trails (drawing px).
roles <- c("handler", "screener", "on the ball", "on the screener")
tags <- now[j <= 4][order(j)]
tags[, `:=`(label = sprintf("%s\n%s", name, roles[j]), tx = sx + c(52, -4, 66, -92), ty = sy + c(16, 32, -6, -4))]





## ═════════════════════════════════════════════════════════════════════════════
## 02 - COURT PANEL -------------------------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

# FIBA half court in the same drawing as the reads pages' Example Play.
# The three-point arc (radius 221.5 around the hoop) meets the corner lines at x = 43.5 and 476.5, y = 112.5.
corner <- asin(46.8 / 221.5)
three_arc <- data.table(a = seq(pi - corner, corner, length.out = 181))
three_arc[, `:=`(sx = 260 + 221.5 * cos(a), sy = 65.7 + 221.5 * sin(a))]

# Corner lines and arc as one path
three <- rbind(data.table(sx = 43.5, sy = 14),
               three_arc[, .(sx, sy)],
               data.table(sx = 476.5, sy = 14))

# Points on a circle or arc
circle <- function(cx, cy, r, from = 0, to = 2 * pi) {
  a <- seq(from, to, length.out = 181)
  data.table(sx = cx + r * cos(a), sy = cy + r * sin(a))
}

# Court panel
court <- ggplot() +
  annotate("rect", xmin = 14, xmax = 506, ymin = 14, ymax = 402, fill = "#e9eff9", colour = "#d9dfe8") +
  annotate("rect", xmin = 179.6, xmax = 340.4, ymin = 14, ymax = 204.3, fill = NA, colour = MUTED, alpha = 0.7) +
  geom_path(data = circle(260, 204.3, 59), aes(sx, sy), colour = MUTED, alpha = 0.7) +
  geom_path(data = three, aes(sx, sy), colour = MUTED, alpha = 0.7) +
  geom_path(data = circle(260, 65.7, 41, 0, pi), aes(sx, sy), colour = MUTED, alpha = 0.7) +
  annotate("segment", x = 230.5, xend = 289.5, y = 53.4, yend = 53.4, colour = MUTED, linewidth = 1) +
  geom_path(data = circle(260, 65.7, 7), aes(sx, sy), colour = "#142030", linewidth = 0.8) +
  geom_path(data = arc, aes(sx, sy), colour = MUTED, linetype = "dashed", linewidth = 0.6) +
  geom_text(data = tags, aes(tx, ty, label = label, colour = side), size = 2.9, lineheight = 0.9,
            fontface = "bold") +
  geom_point(data = trail, aes(sx, sy, colour = side), size = 1.4, alpha = 0.5) +
  geom_point(data = now[side == "other"], aes(sx, sy), shape = 21, size = 3, stroke = 1, colour = MUTED,
             fill = "white") +
  geom_point(data = now[side != "other"], aes(sx, sy, colour = side), size = 4) +
  annotate("text", x = 260 + lvl_r * cos(0.2), y = 65.7 + lvl_r * sin(0.2) + 12, label = "screener's level",
           colour = MUTED, size = 2.9, hjust = 0) +
  scale_colour_manual(values = c(attack = OFFENSE, defense = DEFENSE), guide = "none") +
  scale_y_reverse() +
  coord_fixed(xlim = c(14, 506), ylim = c(402, 14), expand = FALSE) +
  labs(title = "On the Court at −0.4 s",
       subtitle = "Dots Trail Each Screen Player's Last 0.8 s") +
  theme_void(base_size = 11) +
  theme(plot.title = element_text(face = "bold", hjust = 0.5),
        plot.subtitle = element_text(colour = MUTED, hjust = 0.5, margin = margin(2, 0, 6, 0)))





## ═════════════════════════════════════════════════════════════════════════════
## 03 - PROBABILITY PANEL -------------------------------------------------------
## ═════════════════════════════════════════════════════════════════════════════

# The live model's five probabilities (held out, in percent) at every frame from -2 s to +1 s.
calls <- unlist(EX$calls)
live <- rbindlist(lapply(seq_along(offs), function(i) {
  data.table(off = offs[i], call = calls, p = unlist(EX$probs$live[[i]]))
}))
live[, t := off / WINDOW_FPS]

# Each defender's part of every coverage.
# The ball handler's defender goes over, under or switches.
# The screener's defender shows, drops or switches.
live[, ball := fcase(startsWith(call, "over"), "Over", startsWith(call, "under"), "Under", default = "Switch")]
live[, big := fcase(endsWith(call, "show"), "Show", endsWith(call, "drop"), "Drop", default = "Switch")]

# One defender's three options at every frame, summed over the coverages that share them
parts <- function(col, levels) {
  d <- live[, .(p = sum(p)), by = .(off, t, option = get(col))]
  d[, option := factor(option, levels = levels)]
  d
}
ball <- parts("ball", c("Over", "Under", "Switch"))
big <- parts("big", c("Show", "Drop", "Switch"))

# A strip of centred text, with a thin rule under it when it heads a defender
strip <- function(title, subtitle = NULL, rule = TRUE) {
  g <- ggplot() +
    annotate("text", x = 0.5, y = if (is.null(subtitle)) 0.5 else 0.68, label = title, fontface = "bold", size = 4.6,
             colour = INK)
  if (!is.null(subtitle)) {
    g <- g +
      annotate("text", x = 0.5, y = 0.2, label = subtitle, size = 3.9, colour = MUTED)
  }
  if (rule) {
    g <- g +
      annotate("segment", x = 0, xend = 1, y = 0.02, yend = 0.02, colour = "#d9dfe8", linewidth = 0.5)
  }
  g +
    coord_cartesian(xlim = c(0, 1), ylim = c(0, 1), expand = FALSE) +
    theme_void()
}

# The key beside a trace: colour square, option and its share at the court view's moment.
# Rows sit level with the thirds of the trace, and the largest share is bold.
key <- function(d) {
  k <- d[off == STILL][order(option)]
  k[, `:=`(y = c(5, 3, 1) * 100 / 6, top = p == max(p))]
  ggplot(k) +
    geom_point(aes(0.06, y, colour = option), shape = 15, size = 3.4) +
    geom_text(aes(0.16, y, label = option, fontface = ifelse(top, "bold", "plain")), hjust = 0, size = 3.7,
              colour = ifelse(k$top, INK, MUTED)) +
    geom_text(aes(0.96, y, label = sprintf("%.0f%%", p), fontface = ifelse(top, "bold", "plain")), hjust = 1, size = 3.7,
              colour = ifelse(k$top, INK, MUTED)) +
    scale_colour_manual(values = OPTION_COLS, guide = "none") +
    coord_cartesian(xlim = c(0, 1), ylim = c(0, 100), expand = FALSE) +
    theme_void()
}

# One defender's stacked trace from -2 s to +1 s.
# The dashed line marks the pick frame and the solid line the court view's moment.
trace <- function(d) {
  ggplot(d, aes(t, p, fill = option)) +
    geom_area(colour = "#2B303B", linewidth = 0.3) +
    geom_vline(xintercept = 0, colour = "white", linetype = "dashed", linewidth = 0.4) +
    geom_vline(xintercept = STILL / WINDOW_FPS, colour = INK, linewidth = 0.5, alpha = 0.7) +
    scale_fill_manual(values = OPTION_COLS, guide = "none") +
    scale_x_continuous(breaks = c(-2, STILL / WINDOW_FPS, 0, 1), labels = c("−2 s", "−0.4 s", "0 s", "+1 s"),
                       expand = c(0, 0)) +
    scale_y_continuous(expand = c(0, 0)) +
    coord_cartesian(xlim = c(-2, 1), ylim = c(0, 100)) +
    theme_void(base_size = 11) +
    theme(axis.text.x = element_text(colour = MUTED, size = 9, margin = margin(3, 0, 0, 0)),
          plot.margin = margin(0, 14, 4, 4))
}

# Title, then each defender's heading, key and trace
players <- unlist(EX$names)
design <- "
TT
AA
BC
DD
EF
"
probs <- wrap_plots(T = strip("Model Probabilities", sprintf("Percentages at −0.4 s · Recorded Coverage %s",
                                                             gsub("\\b([a-z])", "\\U\\1", EX$call, perl = TRUE)),
                              rule = FALSE),
                    A = strip(sprintf("On Ball · %s", players[3])),
                    B = key(ball),
                    C = trace(ball),
                    D = strip(sprintf("On Screen · %s", players[4])),
                    E = key(big),
                    F = trace(big),
                    design = design,
                    widths = c(0.42, 1),
                    heights = c(0.34, 0.26, 1, 0.26, 1))

# Both panels side by side, saved
fig <- wrap_plots(court, probs, widths = c(1, 1.15)) +
  plot_annotation(title = "Fall's Screen for Marcos, Barcelona vs Gran Canaria",
                  caption = "SkillCorner tracking, Liga ACB 2025-26, game 188630. Hoop at the top.",
                  theme = theme(plot.title = element_text(face = "bold", size = 14, hjust = 0.5),
                                plot.caption = element_text(colour = MUTED)))
ggsave(file.path(out_dir, "example_play.png"), fig, width = 11, height = 5.2, dpi = 160, bg = "white")

# Report each defender's shares at -0.4 s
at <- rbind(ball[off == STILL], big[off == STILL])
cat("README figure written | at -0.4 s:", paste(sprintf("%s %.0f%%", at$option, at$p), collapse = ", "), "\n")
