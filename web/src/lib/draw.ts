// Draws one moment of a possession on the canvas: court, hulls, players, ball, the trace panel's pair and the
// caption. The clock and score are on the page, not the canvas, except in a recorded video (drawHeader). Ported
// from draw(), drawPlayer(), drawHeader() and drawCaption() in the Shiny app's www/player.js.

import { canvasType } from "./appearance.svelte";
import { annContext, drawAnnotationsOver, drawBallTrail, drawAnnotationsUnder, type AnnSections } from "./annotate";
import { controlAt, drawControl, motionLimits } from "./control";
import { logoImage } from "./logos.svelte";
import { COLORS, HALF_L, HALF_W, HEADER_TOP, HOOP_X, MARGIN, PAD, REACH, courtLayout, drawCourt, px, py, type CourtView, type Layout } from "./court";
import type { LaneFrame } from "./coverage";
import { clamp, clock, convexHull, polygonArea, quarter, type Point } from "./geometry";
import { ballHandler, blend, cursorAt, FPS, type Cursor } from "./sequence";
import { withAlpha } from "./teamColors";
import { PATH_HALF } from "./motion";
import { metricInfo, playerValue, type Metric } from "./trace";
import type { Play, PlayerTrack, Sample, TeamColors } from "./types";

// The canvas text font: the Play Viewer font from the Font menu (lib/appearance.svelte.ts), read on every draw.
const font = () => canvasType.family;
const CAPTION_FRAMES = 20;   // how long an event label stays up (0.8 s), unless a newer one crowds it out sooner

export interface DrawOptions {
  view: CourtView;
  showDef: boolean;
  showOff: boolean;
  showArch: boolean;
  /** A fading trail behind each player: where he has been over the last 0.6 s, so its length shows his speed. */
  showTrails: boolean;
  /** Court control: which team would reach the ball first at each spot (control.ts). */
  showControl: boolean;
  /** The tracked games' figures: court control uses each player's motion limits from them (null: one speed for all). */
  sample?: Sample | null;
  /** Annotation sections drawn on the court (annotate.ts). */
  ann: AnnSections;
  /** The player the trace panel follows: ringed, and for a paired measure (nearest opponent, matchup, nearest
   * teammate) joined to the other player by a line with the distance. Null shows nothing. */
  focusPid: number | null;
  /** The trace panel's measure for him. */
  metric: Metric;
  hoverPid: number | null;
  /** The live coverage model's attention share (0-1) per player id at this frame, or null (coverage.ts). */
  attention?: Map<number, number> | null;
  /** The roll-lane experiment's screener and off-ball defenders with their lane values at this frame, or null. */
  lanes?: LaneFrame | null;
  /** Player Groups: each player's position group by player id (G guard, F forward, C center), or null. */
  groups?: Map<number, PlayerGroup> | null;
  /** Move Players (lib/movePlayers.svelte.ts): feet added to each moved player, and the players that can be dragged
   * (ringed), or null with the switch off. */
  moves?: { by: Map<number, [number, number]> | null; movable: Set<number> } | null;
}

export type PlayerGroup = "G" | "F" | "C";
// Player Groups tags: a light colour per group that reads on the dark plate (and on either team's dot).
const GROUP_COLORS: Record<PlayerGroup, string> = { G: "#8CC0FF", F: "#8FD694", C: "#F5B02E" };
// The offensive archetypes grouped into positions, as in the Screen Coverage EDA (web/scripts/explore/coverage.R).
export const GROUP_OF_ARCHETYPE: Record<string, PlayerGroup> = {
  "Primary Ball Handler": "G", "Secondary Ball Handler": "G", "Slasher": "G",
  "Off Screen Shooter": "F", "Movement Shooter": "F", "Stationary Shooter": "F", "Athletic Finisher": "F",
  "Post Scorer": "C", "Roll & Cut Big": "C", "Versatile Big": "C",
};

const LANE_COLOR = "#c98500";
const LANE_HELP = "#1f5fd1";
const LANE_TEXT = "#8CC0FF";   // the lane labels' text: a light blue that reads on the dark label plate
const LANE_STEP = 5;   // frames: the closing speed's 0.2 s
// The roll-lane experiment: the lane from the screener to the rim, each off-ball defender's nearest point on it and
// an arrow for his last 0.2 s, drawn under the dots. The geometry comes from the positions on screen; the gap and
// closing speed printed are the experiment's own inputs (labels drawn later, over the dots).
function drawLanesUnder(ctx: CanvasRenderingContext2D, L: Layout, play: Play, dots: Dot[], c: Cursor, lf: LaneFrame): void {
  const s = dots.find((d) => d.p.id === lf.screener);
  if (!s) return;
  const vx = HOOP_X - s.x, vy = -s.y, len2 = vx * vx + vy * vy;
  if (len2 < 1e-6) return;
  ctx.save();
  ctx.strokeStyle = LANE_COLOR;
  ctx.lineWidth = 3;
  ctx.setLineDash([8, 6]);
  ctx.beginPath();
  ctx.moveTo(px(L, s.x), py(L, s.y));
  ctx.lineTo(px(L, HOOP_X), py(L, 0));
  ctx.stroke();
  for (const h of lf.helpers) {
    const d = dots.find((q) => q.p.id === h.pid);
    if (!d) continue;
    // Nearest point on the lane, and the defender's position 0.2 s earlier (when the footage runs unbroken).
    const u = Math.min(1, Math.max(0, ((d.x - s.x) * vx + (d.y - s.y) * vy) / len2));
    const nx = s.x + u * vx, ny = s.y + u * vy;
    if (h.d != null) {
      ctx.strokeStyle = "#6b6b68";
      ctx.lineWidth = 1.2;
      ctx.setLineDash([2, 4]);
      ctx.beginPath();
      ctx.moveTo(px(L, d.x), py(L, d.y));
      ctx.lineTo(px(L, nx), py(L, ny));
      ctx.stroke();
      ctx.setLineDash([]);
      ctx.fillStyle = LANE_COLOR;
      ctx.beginPath();
      ctx.arc(px(L, nx), py(L, ny), 3.5, 0, 2 * Math.PI);
      ctx.fill();
    }
    const i = c.i0 - LANE_STEP;
    if (i >= 0 && play.frames[c.i0] - play.frames[i] === LANE_STEP) {
      const x0 = d.p.x[i], y0 = d.p.y[i];
      if (!Number.isNaN(x0) && !Number.isNaN(y0) && Math.hypot(d.x - x0, d.y - y0) > 0.3) {
        drawArrow(ctx, px(L, x0), py(L, y0), px(L, d.x), py(L, d.y), LANE_HELP);
      }
    }
  }
  ctx.restore();
}
function drawArrow(ctx: CanvasRenderingContext2D, x0: number, y0: number, x1: number, y1: number, color: string): void {
  const a = Math.atan2(y1 - y0, x1 - x0), head = 7;
  ctx.setLineDash([]);
  ctx.strokeStyle = color;
  ctx.fillStyle = color;
  ctx.lineWidth = 2.5;
  ctx.beginPath();
  ctx.moveTo(x0, y0);
  ctx.lineTo(x1, y1);
  ctx.stroke();
  ctx.beginPath();
  ctx.moveTo(x1, y1);
  ctx.lineTo(x1 - head * Math.cos(a - 0.45), y1 - head * Math.sin(a - 0.45));
  ctx.lineTo(x1 - head * Math.cos(a + 0.45), y1 - head * Math.sin(a + 0.45));
  ctx.closePath();
  ctx.fill();
}
/** Labels over the dots: each off-ball defender's gap to the lane and closing speed, or n/a when not valid. */
function drawLanesOver(ctx: CanvasRenderingContext2D, L: Layout, dots: Dot[], r: number, lf: LaneFrame): void {
  for (const h of lf.helpers) {
    const d = dots.find((q) => q.p.id === h.pid);
    if (!d) continue;
    // Gap to the lane on the first line, closing speed on the second.
    const text = h.d == null ? "lane n/a" : `${h.d.toFixed(1)} ft\n${h.c != null && h.c >= 0 ? "+" : ""}${h.c?.toFixed(1) ?? "?"} ft/s`;
    const lines = text.split("\n").length;
    drawTag(ctx, px(L, d.x), py(L, d.y) + r + 12 + (lines - 1) * 6.5, text, LANE_TEXT, 10);
  }
}

// A light lavender (was #9b5de5), so the % stands out on the pill's near-black fill (owner, 2026-12-03).
const ATT_COLOR = "#C9A3FF";
// The coverage model's attention: the share of the four screen players' attention each player gets, in a pill touching
// the upper left of every player on the court (0% when he gets none; owner, 2026-12-03).
function drawAttention(ctx: CanvasRenderingContext2D, L: Layout, dots: Dot[], r: number, att: Map<number, number>): void {
  for (const d of dots) {
    drawScript(ctx, L, d, r, true, `${Math.round(100 * (att.get(d.p.id) ?? 0))}%`, COLORS.panel, ATT_COLOR, ATT_COLOR, true);
  }
}

/** The ball, drawn as a basketball (owner, 2026-12-03): orange with black seams, a straight one across and one up the
 * middle and a curved one on each side, inside a dark outline. */
function drawBasketball(ctx: CanvasRenderingContext2D, x: number, y: number, rad: number): void {
  ctx.save();
  ctx.beginPath();
  ctx.arc(x, y, rad, 0, 2 * Math.PI);
  ctx.fillStyle = COLORS.ball;
  ctx.fill();
  ctx.clip();
  ctx.beginPath();
  ctx.moveTo(x - rad, y); ctx.lineTo(x + rad, y);
  ctx.moveTo(x, y - rad); ctx.lineTo(x, y + rad);
  for (const side of [-1, 1]) {
    ctx.moveTo(x + side * 0.72 * rad, y - rad);
    ctx.quadraticCurveTo(x + side * 0.22 * rad, y, x + side * 0.72 * rad, y + rad);
  }
  ctx.lineWidth = Math.max(0.8, rad / 7);
  ctx.strokeStyle = "#141414";
  ctx.stroke();
  ctx.restore();
  ctx.beginPath();
  ctx.arc(x, y, rad, 0, 2 * Math.PI);
  ctx.lineWidth = 1.2;
  ctx.strokeStyle = "#141414";
  ctx.stroke();
}

/** What the page shows beside the canvas about the frame just drawn: rosters and clocks. */
export interface FrameInfo {
  onCourt: number[];
  handler: number | null;
  areaOff: number | null;
  areaDef: number | null;
  gameClock: string;
  shotClock: string;
  /** Every player dot drawn, in CSS pixels, so a click on the canvas can find the player under it. */
  hits: { id: number; x: number; y: number; r: number }[];
  /** The court's box in CSS pixels, and whether the backcourt (the half the offense is not attacking) is the left
   * half, for the cards placed over it. */
  box: { left: number; top: number; w: number; h: number; backLeft: boolean; floorRight: number };
  /** Index of the tracking frame drawn (the earlier of the two being blended). */
  i0: number;
  /** With court control on: the offense's share of the whole court and of its attacking half, or null. */
  control: { court: number; half: number } | null;
  /** Pixels per foot and the drawing's direction (-1 when the play is rotated to the camera's view), to turn a drag on
   * the canvas into feet. */
  scale: { s: number; f: 1 | -1 };
}

interface Dot {
  p: PlayerTrack;
  x: number;
  y: number;
  /** Move Players: how far the dot was moved from the tracked position (feet), when it was. */
  moved?: [number, number];
}

// Archetype colours are the roster tags' (--arch-<slot> in app.css); each is read from the page once.
const archColors = new Map<string, string>();
function archColor(slot: string): string {
  let color = archColors.get(slot);
  if (color === undefined) {
    color = getComputedStyle(document.documentElement).getPropertyValue(`--arch-${slot}`).trim() || COLORS.muted;
    archColors.set(slot, color);
  }
  return color;
}

// Ball height (ft) at which the drawn ball is twice its floor size, and the height past which it stops growing
// (tracking noise can throw the ball's z well above any real arc).
const BALL_Z_DOUBLE = 10;
const BALL_Z_MAX = 20;

// Player dots are this much larger than they first were; the archetype tags beside them keep their old size.
const DOT_GROWTH = 1.15;

// The archetype tag under a dot is abbreviated; the roster beside the court spells it out.
const ARCH_ABBR: Record<string, string> = {
  "Slasher": "Slsh", "Roll & Cut Big": "R&C", "Athletic Finisher": "AthF", "Movement Shooter": "Mvmt",
  "Primary Ball Handler": "PBH", "Post Scorer": "Post", "Off Screen Shooter": "OffScr", "Stationary Shooter": "Stnry",
  "Secondary Ball Handler": "SBH", "Versatile Big": "VstlBig", "Point of Attack": "PoA", "Helper": "Hlpr",
  "Chaser": "Chsr", "Anchor Big": "Anchr",
};

// A colour mixed with white, like the roster tag's color-mix(in srgb, colour 75%, white).
function tint(color: string, share = 0.75): string {
  const m = /^#?([0-9a-f]{6})$/i.exec(color.trim());
  if (!m) return color;
  const v = parseInt(m[1], 16);
  return `rgb(${[16, 8, 0].map((s) => Math.round(share * ((v >> s) & 255) + (1 - share) * 255)).join(",")})`;
}

const shotClockText = (seconds: number): string => (Number.isNaN(seconds) ? "–" : String(Math.ceil(seconds)));

// A team's hull: filled in its primary colour, outlined in whichever of its colours shows best on the floor.
// Returns its area in square feet whether or not it is drawn, or null when fewer than three players are placed.
function drawHull(ctx: CanvasRenderingContext2D, L: Layout, dots: Dot[], kit: TeamColors, show: boolean): number | null {
  const poly = convexHull(dots.map((d): Point => [d.x, d.y]));
  if (poly.length < 3) return null;
  if (!show) return polygonArea(poly);
  ctx.beginPath();
  poly.forEach((q, i) => (i ? ctx.lineTo(px(L, q[0]), py(L, q[1])) : ctx.moveTo(px(L, q[0]), py(L, q[1]))));
  ctx.closePath();
  ctx.globalAlpha = 0.5;
  ctx.fillStyle = kit.fill;
  ctx.fill();
  ctx.globalAlpha = 1;
  ctx.lineWidth = 2;
  ctx.lineJoin = "round";
  ctx.strokeStyle = kit.mark;
  ctx.stroke();
  return polygonArea(poly);
}

// The glow round the ball handler: his team's secondary colour, strongest at the dot's edge and fading out.
function drawHalo(ctx: CanvasRenderingContext2D, x: number, y: number, r: number, color: string): void {
  const reach = r + Math.max(9, 0.6 * r);
  const glow = ctx.createRadialGradient(x, y, r - 1, x, y, reach);
  glow.addColorStop(0, withAlpha(color, 0.95));
  glow.addColorStop(0.35, withAlpha(color, 0.55));
  glow.addColorStop(1, withAlpha(color, 0));
  ctx.beginPath();
  ctx.arc(x, y, reach, 0, 2 * Math.PI);
  ctx.fillStyle = glow;
  ctx.fill();
}

// A ring hugging a dot, in a team's secondary colour, over a faint dark line so a white or yellow ring still
// shows on the floor.
function drawRing(ctx: CanvasRenderingContext2D, x: number, y: number, r: number, color: string, width: number): void {
  const at = r + 1 + width / 2;
  ctx.beginPath();
  ctx.arc(x, y, at, 0, 2 * Math.PI);
  ctx.lineWidth = width + 2;
  ctx.strokeStyle = "rgba(11, 14, 20, .45)";
  ctx.stroke();
  ctx.lineWidth = width;
  ctx.strokeStyle = color;
  ctx.stroke();
}

// A player dot: a disc of his team's primary colour with the number on it. The ball handler glows in his team's
// secondary colour; the player hovered in a roster is ringed in it. With the Data Quality annotations on, a
// position extrapolated rather than seen on screen is drawn faint with a dashed edge.
function drawPlayer(ctx: CanvasRenderingContext2D, L: Layout, d: Dot, r: number, kit: TeamColors, hasBall: boolean, o: DrawOptions,
                    faint = false): void {
  const x = px(L, d.x), y = py(L, d.y);
  if (hasBall) drawHalo(ctx, x, y, r, kit.edge);
  ctx.beginPath();
  ctx.arc(x, y, r, 0, 2 * Math.PI);
  ctx.globalAlpha = faint ? 0.45 : 1;
  ctx.fillStyle = kit.fill;
  ctx.fill();
  ctx.globalAlpha = 1;
  if (faint) {
    ctx.setLineDash([3, 2]);
    ctx.lineWidth = 1.6;
    ctx.strokeStyle = "rgba(11, 14, 20, .8)";
  } else {
    ctx.lineWidth = 1;
    ctx.strokeStyle = "rgba(11, 14, 20, .35)";
  }
  ctx.stroke();
  ctx.setLineDash([]);
  ctx.fillStyle = kit.ink;
  ctx.font = `700 ${Math.round(r * (d.p.jersey.length > 1 ? 0.95 : 1.1))}px ${font()}`;
  ctx.textAlign = "center";
  ctx.textBaseline = "middle";
  ctx.fillText(d.p.jersey, x, y + 0.5);
  if (o.hoverPid === d.p.id) drawRing(ctx, x, y, r, kit.edge, 2.5);
}

// Move Players: where a moved player really was, as a faint dashed circle joined to his moved dot by a thin line.
function drawGhost(ctx: CanvasRenderingContext2D, L: Layout, d: Dot, r: number, kit: TeamColors): void {
  if (!d.moved) return;
  const x = px(L, d.x), y = py(L, d.y), gx = px(L, d.x - d.moved[0]), gy = py(L, d.y - d.moved[1]);
  ctx.beginPath();
  ctx.moveTo(gx, gy);
  ctx.lineTo(x, y);
  ctx.lineWidth = 1.5;
  ctx.strokeStyle = "rgba(11, 14, 20, .55)";
  ctx.stroke();
  ctx.beginPath();
  ctx.arc(gx, gy, r, 0, 2 * Math.PI);
  ctx.globalAlpha = 0.3;
  ctx.fillStyle = kit.fill;
  ctx.fill();
  ctx.globalAlpha = 1;
  ctx.setLineDash([3, 2]);
  ctx.lineWidth = 1.4;
  ctx.strokeStyle = "rgba(11, 14, 20, .7)";
  ctx.stroke();
  ctx.setLineDash([]);
}

// A small dark label centred on (x, cy). "\n" in the text stacks lines on one plate.
function drawTag(ctx: CanvasRenderingContext2D, x: number, cy: number, text: string, color: string, size: number): void {
  ctx.font = `700 ${size}px ${font()}`;
  const lines = text.split("\n"), lh = size + 3;
  const w = Math.max(...lines.map((t) => ctx.measureText(t).width)) + 10, h = size + 7 + (lines.length - 1) * lh, left = x - w / 2;
  ctx.fillStyle = COLORS.panel;
  ctx.globalAlpha = 0.92;
  ctx.beginPath();
  ctx.roundRect(left, cy - h / 2, w, h, 4);
  ctx.fill();
  ctx.globalAlpha = 1;
  ctx.fillStyle = color;
  ctx.textAlign = "center";
  ctx.textBaseline = "middle";
  lines.forEach((t, i) => ctx.fillText(t, left + w / 2, cy + 0.5 + (i - (lines.length - 1) / 2) * lh));
}

// A small pill attached to the right of a dot, like an exponent (above) or a subscript (below). Used for the
// archetype, in an outlined pill of its colour, below the dot.
function drawScript(ctx: CanvasRenderingContext2D, L: Layout, d: Dot, r: number, above: boolean, text: string,
                    fill: string, stroke: string, ink: string, leftSide = false): void {
  const size = Math.round(clamp((0.62 * r) / DOT_GROWTH, 8.5, 11)), h = size + 4;   // sized as before the dots grew
  ctx.font = `700 ${size}px ${font()}`;
  const w = ctx.measureText(text).width + 8;
  const left = leftSide ? px(L, d.x) - 0.62 * r - w : px(L, d.x) + 0.62 * r, cy = py(L, d.y) + (above ? -0.82 : 0.82) * r;
  ctx.beginPath();
  ctx.roundRect(left, cy - h / 2, w, h, h / 2);
  ctx.fillStyle = fill;
  ctx.fill();
  ctx.lineWidth = 1.2;
  ctx.strokeStyle = stroke;
  ctx.stroke();
  ctx.fillStyle = ink;
  ctx.textAlign = "center";
  ctx.textBaseline = "middle";
  ctx.fillText(text, left + w / 2, cy + 0.5);
}

// Player trails: the path each player covered over the last TRAIL_FRAMES frames of play, so its length is his speed
// (a sprint at about 20 ft/s leaves 12 ft, a walk a foot or two, standing still nothing). Positions are averaged
// over a few neighbouring frames to iron out tracking jitter; a trail never crosses a cut in the footage or a
// missing position, and one whose ends are less than TRAIL_MIN ft apart fades out.
const TRAIL_FRAMES = 15;   // 0.6 s at 25 fps
// Frames averaged on each side (never later than the current frame): PATH_HALF, as for speed (lib/motion.ts).
const TRAIL_MIN = 1.5;     // ft: below this the trail is not drawn; it reaches full strength TRAIL_FADE ft later
const TRAIL_FADE = 2;

// A player's smoothed position at frame index i, using only frames joined to it, no later than `last`.
function smoothAt(play: Play, p: PlayerTrack, i: number, last: number): Point | null {
  let sx = 0, sy = 0, n = 0;
  const half = PATH_HALF;
  for (let j = i; j >= Math.max(0, i - half) && !Number.isNaN(p.x[j]); j--) {
    sx += p.x[j]; sy += p.y[j]; n++;
    if (j > 0 && play.frames[j] - play.frames[j - 1] !== 1) break;
  }
  for (let j = i + 1; j <= Math.min(last, i + half) && play.frames[j] - play.frames[j - 1] === 1 && !Number.isNaN(p.x[j]); j++) {
    sx += p.x[j]; sy += p.y[j]; n++;
  }
  return n ? [sx / n, sy / n] : null;
}

// The trail's points in feet, from the dot back in time: the dot itself, then one point per earlier frame, the
// last one cut to end exactly TRAIL_FRAMES frames back.
function trailPoints(play: Play, d: Dot, c: Cursor): Point[] {
  const pts: Point[] = [[d.x, d.y]];
  let prev: Point | null = null;
  for (let i = c.i0; i >= 0; i--) {
    if (i < c.i0 && play.frames[i + 1] - play.frames[i] !== 1) break;
    const q0 = smoothAt(play, d.p, i, c.i0);
    if (!q0) break;
    const q: Point = d.moved ? [q0[0] + d.moved[0], q0[1] + d.moved[1]] : q0;
    const age = c.i0 - i + c.t;
    if (age > TRAIL_FRAMES) {
      if (prev) {
        const k = TRAIL_FRAMES - (age - 1);   // share of the step from the previous point to this one
        pts.push([prev[0] + (q[0] - prev[0]) * k, prev[1] + (q[1] - prev[1]) * k]);
      }
      break;
    }
    pts.push(q);
    prev = q;
  }
  return pts;
}

// A tapering ribbon in the team's floor colour, widest and strongest at the dot and fading to nothing at its tail.
function drawTrail(ctx: CanvasRenderingContext2D, L: Layout, play: Play, d: Dot, c: Cursor, r: number, kit: TeamColors): void {
  const feet = trailPoints(play, d, c);
  if (feet.length < 3) return;
  const head = feet[0], tail = feet[feet.length - 1];
  const strength = clamp((Math.hypot(head[0] - tail[0], head[1] - tail[1]) - TRAIL_MIN) / TRAIL_FADE, 0, 1);
  if (strength <= 0) return;
  const pts = feet.map((q): Point => [px(L, q[0]), py(L, q[1])]);
  const n = pts.length, half = 0.6 * r, left: Point[] = [], right: Point[] = [];
  let nx = 0, ny = 0;
  for (let k = 0; k < n; k++) {
    const a = pts[Math.max(0, k - 1)], b = pts[Math.min(n - 1, k + 1)];
    const dx = b[0] - a[0], dy = b[1] - a[1], len = Math.hypot(dx, dy);
    if (len > 1e-6) { nx = -dy / len; ny = dx / len; }
    const w = half * (1 - k / (n - 1));
    left.push([pts[k][0] + nx * w, pts[k][1] + ny * w]);
    right.push([pts[k][0] - nx * w, pts[k][1] - ny * w]);
  }
  ctx.beginPath();
  left.forEach((q, k) => (k ? ctx.lineTo(q[0], q[1]) : ctx.moveTo(q[0], q[1])));
  for (let k = n - 1; k >= 0; k--) ctx.lineTo(right[k][0], right[k][1]);
  ctx.closePath();
  const fade = ctx.createLinearGradient(pts[0][0], pts[0][1], pts[n - 1][0], pts[n - 1][1]);
  fade.addColorStop(0, withAlpha(kit.mark, 0.6 * strength));
  fade.addColorStop(1, withAlpha(kit.mark, 0));
  ctx.fillStyle = fade;
  ctx.fill();
}

// The trace panel's pair: a dark line from the followed player to his nearest opponent, drawn under the dots.
function drawPairLine(ctx: CanvasRenderingContext2D, L: Layout, a: Dot, b: Dot): void {
  ctx.beginPath();
  ctx.moveTo(px(L, a.x), py(L, a.y));
  ctx.lineTo(px(L, b.x), py(L, b.y));
  ctx.lineWidth = 2.5;
  ctx.lineCap = "round";
  ctx.strokeStyle = "rgba(11, 14, 20, .75)";
  ctx.stroke();
}

// The header of a recorded video, on one line above the court: quarter, shot clock, game clock and the score at
// the start of the possession. On the page these live outside the canvas, so a saved video would otherwise not
// say what it shows.
// The shot clock and game clock sit in fixed slots (two and four digits, right-aligned), so the line keeps its place
// as they run.
function drawHeader(ctx: CanvasRenderingContext2D, L: Layout, play: Play, c: Cursor): void {
  const homeIsOff = play.off === play.home, gap = "   ·   ";
  const home = homeIsOff ? play.colors.off : play.colors.def, away = homeIsOff ? play.colors.def : play.colors.off;
  const parts: [string, string, number, number][] = [
    [`${quarter(play.period)}  `, COLORS.paperInk, 700, 0], [shotClockText(play.sc[c.i0]), COLORS.risk, 700, 2],
    [`  ${clock(play.gc[c.i0])}`, COLORS.paperInk, 700, 4], [gap, COLORS.paperMuted, 400, 0], [play.home, home.text, 700, 0],
    [`  ${play.homeScore} – ${play.awayScore}  `, COLORS.paperInk, 700, 0], [play.away, away.text, 700, 0]];
  const span = (size: number) => parts.reduce((sum, [text, , weight, digits]) => {
    ctx.font = `${weight} ${size}px ${font()}`;
    return sum + slotWidth(ctx, text, digits);
  }, 0);
  const size = Math.max(9, Math.min(15, Math.floor((15 * (L.W - 24)) / span(15))));
  let x = L.W / 2 - span(size) / 2;
  ctx.textBaseline = "middle";
  for (const [text, color, weight, digits] of parts) {
    ctx.font = `${weight} ${size}px ${font()}`;
    ctx.fillStyle = color;
    const w = slotWidth(ctx, text, digits);
    ctx.textAlign = digits ? "right" : "left";
    ctx.fillText(text, digits ? x + w : x, L.top - HEADER_TOP / 2);
    x += w;
  }
  ctx.textAlign = "left";
}

// The width a text takes in a fixed slot of `digits` digits at the current font: as if every digit were the font's
// widest, and never less than the text itself. With digits = 0, the text's own width.
function slotWidth(ctx: CanvasRenderingContext2D, text: string, digits: number): number {
  const own = ctx.measureText(text).width;
  if (!digits) return own;
  const wide = Math.max(...[..."0123456789"].map((d) => ctx.measureText(d).width));
  const n = Math.max(digits, text.replace(/\D/g, "").length);
  return Math.max(own, ctx.measureText(text.replace(/\d/g, "")).width + wide * n);
}

export const DATA_CREDIT = "Data: Liga Endesa ACB 2025/2026 via SkillCorner";

// The line under the court, centred between the court's baseline-to-baseline floor and the bottom of the canvas,
// and kept within the floor's width. Left, level with the floor's left edge: the playback seconds and the tracking frame
// ("9.40 s | Frame 69928", numbers bold), or in a recorded video the data credit (on the page it is in the tab bar; a
// video leaves the page behind). Right, level with the floor's right edge: the event labels of the last 0.8 s, at most
// two; when two do not fit beside the left text, only the newest, cut short if even that does not fit.
function drawCaption(ctx: CanvasRenderingContext2D, L: Layout, labels: string[], secs: number, frame: number, credit: boolean): void {
  const xa = px(L, -HALF_L), xb = px(L, HALF_L), floorBottom = Math.max(py(L, -HALF_W), py(L, HALF_W));
  const x0 = Math.min(xa, xb), x1 = Math.max(xa, xb), y = (floorBottom + L.H) / 2;
  // Everything is centred on y, halfway between the floor's bottom edge and the canvas's: text by the height of its
  // digits (sat on a baseline half that height below y, so the numbers do not ride high), the separator as a drawn bar
  // of even length above and below y (owner, 2026-12-03).
  const baseline = (size: number) => {
    ctx.font = `700 ${size}px ${font()}`;
    return y + ctx.measureText("0").actualBoundingBoxAscent / 2;
  };
  ctx.textBaseline = "alphabetic";
  ctx.textAlign = "left";
  const base = baseline(credit ? 11 : 12);
  // Each number sits in a slot as wide as its widest value ("00.00 s", a six-digit frame), so the line never shifts as
  // the clock runs (9.56 s to 10.36 s, say): the seconds end at their slot's right edge, the frame starts at its left.
  const left: [string, string, number, number][] = credit
    ? [[DATA_CREDIT, COLORS.paperMuted, 400, 0]]
    : [[`${secs.toFixed(2)} s`, COLORS.paperInk, 700, 4], ["  |  ", COLORS.paperMuted, 400, 0], ["Frame ", COLORS.paperMuted, 400, 0], [String(frame), COLORS.paperInk, 700, -6]];
  let x = x0;
  for (const [text, color, weight, digits] of left) {
    ctx.font = `${weight} ${credit ? 11 : 12}px ${font()}`;
    ctx.fillStyle = color;
    const w = slotWidth(ctx, text, Math.abs(digits));
    if (text.trim() === "|") {
      ctx.beginPath();
      ctx.moveTo(Math.round(x + w / 2) + 0.5, y - 7);
      ctx.lineTo(Math.round(x + w / 2) + 0.5, y + 7);
      ctx.lineWidth = 1;
      ctx.strokeStyle = color;
      ctx.stroke();
    } else {
      ctx.textAlign = digits > 0 ? "right" : "left";
      ctx.fillText(text, digits > 0 ? x + w : x, base);
    }
    x += w;
  }
  ctx.textAlign = "left";
  if (!labels.length) return;
  const labelBase = baseline(13);
  ctx.fillStyle = COLORS.paperInk;
  ctx.textAlign = "right";
  const room = x1 - x - 24;
  const both = labels.join("   ·   ");
  let text = ctx.measureText(both).width <= room ? both : labels[labels.length - 1];
  if (ctx.measureText(text).width > room) {
    while (text.length > 1 && ctx.measureText(`${text}…`).width > room) text = text.slice(0, -1);
    text = `${text.trimEnd()}…`;
  }
  ctx.fillText(text, x1, labelBase);
}

/**
 * Draw the scene at playback position `pos` (an index into `seq`, fractional between frames).
 * @param header Draw the clock and score on the canvas too (while a video is recorded).
 * @returns what is on court at that moment, or null when there is no play to draw.
 */
export function drawScene(ctx: CanvasRenderingContext2D, W: number, H: number, dpr: number, play: Play | null, seq: number[],
                          pos: number, o: DrawOptions, header = false): FrameInfo | null {
  const L = courtLayout(W, H, o.view, header ? HEADER_TOP : PAD.top, play?.leftHoop ? -1 : 1);
  ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
  ctx.fillStyle = COLORS.paper;
  ctx.fillRect(0, 0, W, H);
  drawCourt(ctx, L, dpr, play ? logoImage(play.homeTeam) : null);
  if (!play || !seq.length) return null;

  const c = cursorAt(play, seq, pos), frame = play.frames[c.i0];
  const dots: Record<"off" | "def", Dot[]> = { off: [], def: [] };
  for (const p of play.players) {
    const x = blend(p.x, c), y = blend(p.y, c);
    const mv = o.moves?.by?.get(p.id);
    if (x != null && y != null) dots[p.role].push(mv ? { p, x: x + mv[0], y: y + mv[1], moved: mv } : { p, x, y });
  }
  const r = clamp(1.2 * DOT_GROWTH * L.s, 9 * DOT_GROWTH, 22 * DOT_GROWTH), handler = ballHandler(play, frame);

  ctx.save();
  ctx.beginPath();
  const reach = (REACH - MARGIN) * L.s;   // someone inbounding stands outside the layout's narrow margin
  ctx.rect(L.left - reach, L.top - reach, L.cw + 2 * reach, L.ch + 2 * reach);
  ctx.clip();
  const areaDef = drawHull(ctx, L, dots.def, play.colors.def, o.showDef);
  const areaOff = drawHull(ctx, L, dots.off, play.colors.off, o.showOff);
  // Court control goes over the hulls (their fill would hide it) and under everything else, at the tracking frame.
  const cc = o.showControl ? controlAt(play, c.i0, motionLimits(play, o.sample ?? null)) : null;
  if (cc) drawControl(ctx, L, cc, { off: play.colors.off.fill, def: play.colors.def.fill });
  const all = dots.def.concat(dots.off);
  if (o.showTrails) for (const d of all) drawTrail(ctx, L, play, d, c, r, play.colors[d.p.role]);
  const k = annContext(ctx, L, play, c, r, all);
  drawAnnotationsUnder(k, o.ann);
  // The ball's recent path goes with the players' trails (owner, 2026-12-03).
  if (o.showTrails) drawBallTrail(k);
  if (o.lanes) drawLanesUnder(ctx, L, play, all, c, o.lanes);
  // The followed player and, for a paired measure, the other player (nearest opponent, matchup, nearest teammate):
  // joined by a line under the dots, each ringed in his team's secondary colour over the dots (the followed player's
  // ring thicker), the distance on top of everything.
  let pair: { a: Dot; b: Dot | null; dist: number | null } | null = null;
  if (o.focusPid != null) {
    const a = all.find((d) => d.p.id === o.focusPid);
    const got = a && metricInfo(o.metric).pair ? playerValue(play, o.focusPid, o.metric, c) : null;
    const b = got?.other != null ? all.find((d) => d.p.id === got.other) ?? null : null;
    if (a && b && got?.v != null) drawPairLine(ctx, L, a, b);
    if (a) pair = { a, b, dist: b ? got?.v ?? null : null };
  }
  if (o.moves) for (const d of all) if (d.moved) drawGhost(ctx, L, d, r, play.colors[d.p.role]);
  for (const d of all) drawPlayer(ctx, L, d, r, play.colors[d.p.role], d.p.id === handler, o, o.ann.quality && d.p.d[c.i0] === 0);
  // Move Players: a dashed light ring round each player that can be dragged.
  if (o.moves) {
    ctx.setLineDash([4, 3]);
    for (const d of all) if (o.moves.movable.has(d.p.id)) drawRing(ctx, px(L, d.x), py(L, d.y), r + 2, COLORS.ink, 1.5);
    ctx.setLineDash([]);
  }
  if (o.attention) drawAttention(ctx, L, all, r, o.attention);
  if (o.lanes) drawLanesOver(ctx, L, all, r, o.lanes);
  if (pair) {
    for (const [d, width] of [[pair.a, 3], [pair.b, 2]] as const) if (d) drawRing(ctx, px(L, d.x), py(L, d.y), r, play.colors[d.p.role].edge, width);
  }
  // Player Groups: G / F / C as a small outlined pill at the top right of each dot (the archetype tag sits below).
  if (o.groups) {
    for (const d of all) {
      const g = o.groups.get(d.p.id);
      if (g) drawScript(ctx, L, d, r, true, g, COLORS.panel, GROUP_COLORS[g], GROUP_COLORS[g]);
    }
  }
  if (o.showArch) {
    for (const d of dots.def.concat(dots.off)) {
      if (!d.p.arch) continue;
      const tag = tint(archColor(d.p.arch.slot));
      drawScript(ctx, L, d, r, false, ARCH_ABBR[d.p.arch.name] ?? d.p.arch.short, COLORS.panel, tag, tag);
    }
  }
  // A moved ball handler takes the ball with him.
  const held = handler != null ? o.moves?.by?.get(handler) : undefined;
  const bx0 = blend(play.ball.x, c), by0 = blend(play.ball.y, c), bz = blend(play.ball.z, c) ?? 0;
  const bx = bx0 != null && held ? bx0 + held[0] : bx0, by = by0 != null && held ? by0 + held[1] : by0;
  if (bx != null && by != null) {
    // The ball grows linearly with its height: floor size at z = 0, twice that at BALL_Z_DOUBLE feet.
    const height = clamp(bz, 0, BALL_Z_MAX);
    drawBasketball(ctx, px(L, bx), py(L, by), clamp(0.55 * L.s, 4.5, 10) * (1 + height / BALL_Z_DOUBLE));
  }
  drawAnnotationsOver(k, o.ann, handler);
  if (pair?.b && pair.dist != null) {
    const mx = (px(L, pair.a.x) + px(L, pair.b.x)) / 2, my = (py(L, pair.a.y) + py(L, pair.b.y)) / 2;
    drawTag(ctx, mx, my, `${pair.dist.toFixed(1)} ft`, COLORS.ink, 11);
  }
  ctx.restore();

  // Passes stay off the caption (they have their own hover card on the timeline).
  const labels = play.events.filter((e) => e.kind !== "pass" && e.kind !== "paint" && frame >= e.f && frame - e.f <= CAPTION_FRAMES).slice(-2).map((e) => e.label);
  if (header) drawHeader(ctx, L, play, c);
  drawCaption(ctx, L, labels, pos / FPS, frame, header);
  return { onCourt: dots.off.concat(dots.def).map((d) => d.p.id), handler, areaOff, areaDef,
           gameClock: clock(play.gc[c.i0]), shotClock: shotClockText(play.sc[c.i0]),
           hits: all.map((d) => ({ id: d.p.id, x: px(L, d.x), y: py(L, d.y), r })),
           box: { left: L.left, top: L.top, w: L.cw, h: L.ch, backLeft: L.f === 1,
                  floorRight: Math.min(Math.max(px(L, -HALF_L), px(L, HALF_L)), L.left + L.cw) }, i0: c.i0,
           control: cc ? { court: cc.offShare, half: cc.offHalf } : null, scale: { s: L.s, f: L.f } };
}
