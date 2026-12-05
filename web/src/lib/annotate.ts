// Annotations drawn on the court, by section (the Display panel's Annotations toggles):
//   events    where each action happened: shots, passes, dribbles, drives, screens, closeouts, fouls, rebounds,
//             turnovers
//   defense   coverage on screens, matchup lines and switches, the shot's closest defender, help defenders
//   tracking  each player's openness, the followed or hovered player's speed, the ball's recent path
//   quality   tracking's expected error round each player; extrapolated players are drawn faint (draw.ts)
//   glass     each attacker's rebounding role while a shot is in the air, and every player's position at the last
//             shot's release (ghosts)
// The shot details, possession context, chance quality and season figures are HTML beside the court
// (Annotations.svelte, SidePanel.svelte). Event locations come from the event tables (annotations.R); everything
// else is the tracking at the current frame.

import { canvasType } from "./appearance.svelte";
import { COLORS, px, py, type Layout } from "./court";
import { CONTEST_COLORS, SCREEN_NAMES, coverageText, frameIndex, lastShot, playerOf } from "./context";
import { clamp } from "./geometry";
import { cutTag } from "./cuts";
import { inPaint, motion, PATH_HALF } from "./motion";
import { contestOf } from "./regions";
import type { Cursor } from "./sequence";
import { withAlpha } from "./teamColors";
import type { AnnCut, AnnShot, Play, PlayerTrack, Role, TeamColors } from "./types";

// The canvas text font: the Play Viewer font from the Font menu (lib/appearance.svelte.ts), read on every draw.
const font = () => canvasType.family;
const INK = "#141822";
const LOST = "#E04848";

export interface AnnSections {
  events: boolean;
  defense: boolean;
  /** Each player's position group on his dot: G (guard), F (forward, a wing) or C (center, a big). Drawn in draw.ts. */
  groups: boolean;
  tracking: boolean;
  possession: boolean;
  quality: boolean;
  /** Each attacker's rebounding role while a shot is in the air (crash, back, safety, hold), and every player's spot
   * at the release. */
  glass: boolean;
}

/** A player's drawn position (blended between frames), in feet. */
export interface Spot { p: PlayerTrack; x: number; y: number }

interface Ctx {
  ctx: CanvasRenderingContext2D;
  L: Layout;
  play: Play;
  c: Cursor;
  /** The tracking frame shown (the earlier of the two being blended). */
  frame: number;
  /** Player dot radius, px. */
  r: number;
  spots: Map<number, Spot>;
}

// How long markers stay up, in frames.
// A pass is shown only while the ball is in the air (an interception's cross for a second after); screens, closeouts
// and fouls for about a second after they happen.
const HOLD = { dribble: 8, pass: 0, intercept: 25, drive: 37, cut: 25, screenBefore: 8, screenAfter: 20, closeout: 12,
               foul: 12, faded: 75, closest: 50, switch: 37, ghosts: 150, ball: 20 };

/** When the release ghosts of `shot` go: the first event or touch after the release (not before the flight ends), or
 * HOLD.ghosts after the flight. */
export function ghostEnd(play: Play, shot: AnnShot): number {
  let end = shot.f1 + HOLD.ghosts;
  for (const e of play.events) if (e.f > shot.f + 2 && e.f < end) end = e.f;
  for (const t of play.touches) if (t.f0 > shot.f + 2 && t.f0 < end) end = t.f0;
  return Math.max(end, shot.f1);
}

/** Opacity of something that appears at `start`, stays full until `end`, then fades out over `fade` frames. */
function life(frame: number, start: number, end: number, fade: number): number {
  if (frame < start) return 0;
  if (frame <= end) return 1;
  return clamp(1 - (frame - end) / fade, 0, 1);
}

const kitOf = (play: Play, role: Role): TeamColors => play.colors[role];
const X = (k: Ctx, x: number) => px(k.L, x);
const Y = (k: Ctx, y: number) => py(k.L, y);

/** A player's position at an event's frame (no blending), or null. */
function posAt(k: Ctx, pid: number | undefined, f: number): [number, number] | null {
  const p = playerOf(k.play, pid);
  if (!p) return null;
  const i = frameIndex(k.play, f);
  return Number.isNaN(p.x[i]) ? null : [p.x[i], p.y[i]];
}

/** The ball's tracked spot at frame f, or `near` when the ball is untracked there or more than BALL_OFF ft from it
 * (the ball's calibration is looser than the players'). */
const BALL_OFF = 6;
function ballAt(k: Ctx, f: number, near: [number, number] | null): [number, number] | null {
  const i = frameIndex(k.play, f), x = k.play.ball.x[i], y = k.play.ball.y[i];
  if (Number.isNaN(x) || Number.isNaN(y)) return near;
  if (near && Math.hypot(x - near[0], y - near[1]) > BALL_OFF) return near;
  return [x, y];
}

/** @param dashed true for dashes, "dots" for a dotted line (a pass, owner 2026-12-03).
 * @param trim Pixels to stop short of the end point (the edge of a player dot drawn there). */
function arrow(k: Ctx, x0: number, y0: number, x1: number, y1: number, color: string, width: number, dashed: boolean | "dots", trim = 0): void {
  const { ctx } = k;
  const ax = X(k, x0), ay = Y(k, y0);
  const full = Math.hypot(X(k, x1) - ax, Y(k, y1) - ay);
  if (full - trim < 2) return;
  const ux = (X(k, x1) - ax) / full, uy = (Y(k, y1) - ay) / full;
  const len = full - trim, bx = ax + ux * len, by = ay + uy * len, head = Math.min(10, 0.45 * len);
  ctx.save();
  ctx.strokeStyle = color;
  ctx.fillStyle = color;
  ctx.lineWidth = width;
  ctx.lineCap = "round";
  // Round caps on zero-length dashes draw a row of dots.
  if (dashed === "dots") ctx.setLineDash([0, width + 3.5]);
  else if (dashed) ctx.setLineDash([6, 5]);
  ctx.beginPath();
  ctx.moveTo(ax, ay);
  ctx.lineTo(bx - ux * head * 0.6, by - uy * head * 0.6);
  ctx.stroke();
  ctx.setLineDash([]);
  ctx.beginPath();
  ctx.moveTo(bx, by);
  ctx.lineTo(bx - ux * head - uy * head * 0.55, by - uy * head + ux * head * 0.55);
  ctx.lineTo(bx - ux * head + uy * head * 0.55, by - uy * head - ux * head * 0.55);
  ctx.closePath();
  ctx.fill();
  ctx.restore();
}

// Frames either side averaged when tracing a player's path (tracking jitters by about a foot): the same as the
// positions behind speed (PATH_HALF, lib/motion.ts).

/**
 * A player's tracked path from frame f0 to frame f1 (tracking frame numbers), lightly smoothed, in feet. Breaks in
 * the tracking are bridged by a straight segment.
 */
function pathOf(k: Ctx, pid: number, f0: number, f1: number): [number, number][] {
  const p = playerOf(k.play, pid);
  if (!p) return [];
  const { frames } = k.play, out: [number, number][] = [];
  for (let i = frameIndex(k.play, f0); i < frames.length && frames[i] <= f1; i++) {
    if (frames[i] < f0) continue;
    let sx = 0, sy = 0, n = 0;
    const half = PATH_HALF;
    for (let j = Math.max(0, i - half); j <= Math.min(frames.length - 1, i + half); j++) {
      if (Math.abs(frames[j] - frames[i]) !== Math.abs(j - i) || frames[j] > f1 || frames[j] < f0 || Number.isNaN(p.x[j])) continue;
      sx += p.x[j]; sy += p.y[j]; n++;
    }
    if (n) out.push([sx / n, sy / n]);
  }
  return out;
}

/** An arrow along a path (feet), its head at the end; `trim` px are cut off the end (the edge of a dot there). */
function pathArrow(k: Ctx, path: [number, number][], color: string, width: number, trim = 0): void {
  const pts = path.map(([x, y]) => [X(k, x), Y(k, y)] as [number, number]);
  // Cut `trim` px off the end.
  let cut = trim;
  while (pts.length > 1 && cut > 0) {
    const [ax, ay] = pts[pts.length - 2], [bx, by] = pts[pts.length - 1], seg = Math.hypot(bx - ax, by - ay);
    if (seg > cut) { pts[pts.length - 1] = [bx - ((bx - ax) * cut) / seg, by - ((by - ay) * cut) / seg]; cut = 0; }
    else { pts.pop(); cut -= seg; }
  }
  if (pts.length < 2) return;
  let total = 0;
  for (let i = 1; i < pts.length; i++) total += Math.hypot(pts[i][0] - pts[i - 1][0], pts[i][1] - pts[i - 1][1]);
  if (total < 4) return;
  // The head points along the last few pixels of the path.
  const [bx, by] = pts[pts.length - 1];
  let j = pts.length - 2;
  while (j > 0 && Math.hypot(bx - pts[j][0], by - pts[j][1]) < 8) j--;
  const d = Math.hypot(bx - pts[j][0], by - pts[j][1]) || 1, ux = (bx - pts[j][0]) / d, uy = (by - pts[j][1]) / d;
  const head = Math.min(10, 0.45 * total);
  const { ctx } = k;
  ctx.save();
  ctx.strokeStyle = color;
  ctx.fillStyle = color;
  ctx.lineWidth = width;
  ctx.lineCap = "round";
  ctx.lineJoin = "round";
  ctx.beginPath();
  ctx.moveTo(pts[0][0], pts[0][1]);
  for (let i = 1; i < pts.length - 1; i++) ctx.lineTo(pts[i][0], pts[i][1]);
  ctx.lineTo(bx - ux * head * 0.6, by - uy * head * 0.6);
  ctx.stroke();
  ctx.beginPath();
  ctx.moveTo(bx, by);
  ctx.lineTo(bx - ux * head - uy * head * 0.55, by - uy * head + ux * head * 0.55);
  ctx.lineTo(bx - ux * head + uy * head * 0.55, by - uy * head - ux * head * 0.55);
  ctx.closePath();
  ctx.fill();
  ctx.restore();
}

/** A dribble arrow along a path (feet): the playbook's zigzag, flattening into a straight run and a filled head at the
 * end; `trim` px are cut off the end (the edge of the dot there). */
function squiggleArrow(k: Ctx, path: [number, number][], color: string, width: number, trim = 0): void {
  const pts = path.map(([x, y]) => [X(k, x), Y(k, y)] as [number, number]);
  // Arc length along the path, px.
  const s = [0];
  for (let i = 1; i < pts.length; i++) s.push(s[i - 1] + Math.hypot(pts[i][0] - pts[i - 1][0], pts[i][1] - pts[i - 1][1]));
  const total = s[s.length - 1] - trim;
  if (pts.length < 2 || total < 6) return;
  // The point at arc length u, and the path's direction there (over a few px either side, so jitter never flips it).
  let seg = 1;
  const at = (u: number): [number, number] => {
    while (seg < pts.length - 1 && s[seg] < u) seg++;
    while (seg > 1 && s[seg - 1] > u) seg--;
    const t = (u - s[seg - 1]) / (s[seg] - s[seg - 1] || 1);
    return [pts[seg - 1][0] + (pts[seg][0] - pts[seg - 1][0]) * t, pts[seg - 1][1] + (pts[seg][1] - pts[seg - 1][1]) * t];
  };
  const dir = (u: number): [number, number] => {
    const [ax, ay] = at(Math.max(0, u - 4)), [bx, by] = at(Math.min(total, u + 4));
    const d = Math.hypot(bx - ax, by - ay) || 1;
    return [(bx - ax) / d, (by - ay) / d];
  };
  const head = Math.min(9, 0.45 * total);
  const WAVE = 8, AMP = 3.2, STRAIGHT = head + 5;   // px: zigzag period and height, and the straight run before the tip
  const { ctx } = k;
  ctx.save();
  ctx.strokeStyle = color;
  ctx.fillStyle = color;
  ctx.lineWidth = width;
  ctx.lineCap = "round";
  ctx.lineJoin = "round";
  ctx.beginPath();
  const zig = Math.max(0, total - STRAIGHT);
  for (let u = 0; u <= zig; u += WAVE / 4) {
    // A triangle wave (the zigzag), a quarter period per step.
    const phase = Math.round(u / (WAVE / 4)) % 4, off = phase === 1 ? AMP : phase === 3 ? -AMP : 0;
    const [x, y] = at(u), [ux, uy] = dir(u);
    const px = x - uy * off, py = y + ux * off;
    if (u === 0) ctx.moveTo(px, py); else ctx.lineTo(px, py);
  }
  const [ex, ey] = at(total), [ux, uy] = dir(total - 2);
  ctx.lineTo(ex - ux * head * 0.6, ey - uy * head * 0.6);
  ctx.stroke();
  ctx.beginPath();
  ctx.moveTo(ex, ey);
  ctx.lineTo(ex - ux * head - uy * head * 0.55, ey - uy * head + ux * head * 0.55);
  ctx.lineTo(ex - ux * head + uy * head * 0.55, ey - uy * head - ux * head * 0.55);
  ctx.closePath();
  ctx.fill();
  ctx.restore();
}

/** Where a moving player is now along his action (his tracked spot, held at the action's end once it is over). */
function routeNow(k: Ctx, pid: number, f0: number, f1: number, fallback: [number, number]): [number, number] {
  const path = pathOf(k, pid, f0, Math.min(Math.max(k.frame, f0), f1));
  return path.length ? path[path.length - 1] : fallback;
}

/**
 * A player's whole route for an action (drive, cut, closeout), from its first frame to its last, drawn from the
 * start: the stretch he has already covered in `color`, the rest still ahead of him paler, and the head at the
 * route's end. The colour runs along the route with him.
 */
function routeArrow(k: Ctx, pid: number, f0: number, f1: number, color: string, width: number, dashed = false): void {
  const full = pathOf(k, pid, f0, f1);
  if (full.length < 2) return;
  const { ctx } = k;
  const done = k.frame >= f1 ? full.length : pathOf(k, pid, f0, Math.max(k.frame, f0)).length;
  if (dashed) ctx.setLineDash([6, 5]);
  pathArrow(k, full, done >= full.length ? color : withAlpha(color, 0.35), width);
  if (done >= 2 && done < full.length) {
    ctx.save();
    ctx.strokeStyle = color;
    ctx.lineWidth = width;
    ctx.lineCap = "round";
    ctx.lineJoin = "round";
    ctx.beginPath();
    full.slice(0, done).forEach(([x, y], i) => (i ? ctx.lineTo(X(k, x), Y(k, y)) : ctx.moveTo(X(k, x), Y(k, y))));
    ctx.stroke();
    ctx.restore();
  }
  ctx.setLineDash([]);
}

/** A small dark label centred on (x, y), in px. */
export function tag(ctx: CanvasRenderingContext2D, x: number, y: number, text: string, color: string, size = 10): void {
  ctx.font = `700 ${size}px ${font()}`;
  const w = ctx.measureText(text).width + 8, h = size + 6;
  ctx.fillStyle = withAlpha(COLORS.panel, 0.9);
  ctx.beginPath();
  ctx.roundRect(x - w / 2, y - h / 2, w, h, 4);
  ctx.fill();
  ctx.fillStyle = color;
  ctx.textAlign = "center";
  ctx.textBaseline = "middle";
  ctx.fillText(text, x, y + 0.5);
}

function cross(k: Ctx, x: number, y: number, size: number, color: string): void {
  const { ctx } = k, cx = X(k, x), cy = Y(k, y);
  for (const [w, c] of [[4.5, "rgba(11,14,20,.55)"], [2.5, color]] as const) {
    ctx.beginPath();
    ctx.moveTo(cx - size, cy - size); ctx.lineTo(cx + size, cy + size);
    ctx.moveTo(cx + size, cy - size); ctx.lineTo(cx - size, cy + size);
    ctx.lineWidth = w;
    ctx.lineCap = "round";
    ctx.strokeStyle = c;
    ctx.stroke();
  }
}

function letter(k: Ctx, x: number, y: number, text: string, fill: string, ink: string): void {
  const { ctx } = k, cx = X(k, x), cy = Y(k, y), s = 7;
  ctx.beginPath();
  ctx.moveTo(cx, cy - s); ctx.lineTo(cx + s, cy); ctx.lineTo(cx, cy + s); ctx.lineTo(cx - s, cy);
  ctx.closePath();
  ctx.fillStyle = fill;
  ctx.fill();
  ctx.lineWidth = 1;
  ctx.strokeStyle = "rgba(11,14,20,.6)";
  ctx.stroke();
  ctx.fillStyle = ink;
  ctx.font = `800 8px ${font()}`;
  ctx.textAlign = "center";
  ctx.textBaseline = "middle";
  ctx.fillText(text, cx, cy + 0.5);
}

/** Which way a screen's mark points (unit vector, feet): the way the screener was moving as he got to his spot
 * (owner, 2026-11-30), over the second before the screen, or two if he barely moved. A screener standing still
 * faces the player using the screen, as the mark did before. */
function screenHeading(k: Ctx, s: { f: number; x: number; y: number; scr: number; use: number }): [number, number] {
  for (const back of [25, 50]) {
    const path = pathOf(k, s.scr, s.f - back, s.f);
    if (path.length < 2) continue;
    const [x0, y0] = path[0], [x1, y1] = path[path.length - 1], len = Math.hypot(x1 - x0, y1 - y0);
    if (len >= 1.5) return [(x1 - x0) / len, (y1 - y0) / len];
  }
  const user = posAt(k, s.use, s.f);
  const len = user ? Math.hypot(user[0] - s.x, user[1] - s.y) : 0;
  return user && len > 0.1 ? [(user[0] - s.x) / len, (user[1] - s.y) / len] : [1, 0];
}

// ---- under the players ---------------------------------------------------------------------------

function drawEventsUnder(k: Ctx): void {
  const { ctx, play, frame } = k, ann = play.ann!;
  const off = kitOf(play, "off"), def = kitOf(play, "def");

  // Dribbling: the playbook's zigzag arrow along the ball handler's path, from his first dribble of the touch to where
  // he is now (its head at his dot), fading quickly once the ball leaves his hands (pass, shot, turnover).
  for (const t of play.touches) {
    const first = ann.dribbles.find((d) => d.pid === t.pid && d.f >= t.f0 && d.f <= t.f1);
    if (!first) continue;
    const a = life(frame, first.f, t.f1, HOLD.dribble);
    if (!a) continue;
    const path = pathOf(k, t.pid, first.f, Math.min(frame, t.f1));
    if (frame <= t.f1) {   // the head on his drawn (blended) spot now
      const s = k.spots.get(t.pid);
      if (s) path.push([s.x, s.y]);
    }
    ctx.globalAlpha = 0.9 * a;
    squiggleArrow(k, path, off.mark, 1.8, k.r + 1);
  }
  ctx.globalAlpha = 1;

  for (const p of ann.passes) {
    const a = life(frame, p.f, p.f1, p.lost ? HOLD.intercept : HOLD.pass);
    if (!a || (frame > p.f1 && !p.lost)) continue;
    // Fixed along the ball's flight (owner, 2026-12-03): from the ball at the release to the ball at the catch (or, on an
    // interception, where the defender took it), so the head no longer slides with the receiver while the ball is in
    // the air. Each end falls back to the player's tracked spot there; the cross after an interception marks the steal.
    const passer = p.x0 != null && p.y0 != null ? [p.x0, p.y0] as [number, number] : posAt(k, p.pid, p.f);
    const catcher = p.lost ? p.stealer : p.to;
    const caught = posAt(k, catcher, p.f1) ?? (p.x1 != null && p.y1 != null ? [p.x1, p.y1] as [number, number] : null);
    const from = ballAt(k, p.f, passer), to = ballAt(k, p.f1, caught);
    if (!from || !to) continue;
    ctx.globalAlpha = a;
    if (frame <= p.f1) arrow(k, from[0], from[1], to[0], to[1], p.lost ? LOST : "rgba(20,24,34,.8)", 2.6, "dots", k.r + 2);
    else cross(k, to[0], to[1], 6, LOST);
  }
  ctx.globalAlpha = 1;

  for (const d of ann.drives) {
    const a = life(frame, d.f, d.f1, HOLD.drive);
    if (!a) continue;
    ctx.globalAlpha = 0.85 * a;
    // The driver's whole tracked route, coloured as far as he has got.
    routeArrow(k, d.pid, d.f, d.f1, off.mark, 3.5);
  }
  for (const c of ann.cuts ?? []) {
    const a = life(frame, c.f, c.f1, HOLD.cut);
    if (!a) continue;
    ctx.globalAlpha = 0.85 * a;
    routeArrow(k, c.pid, c.f, c.f1, off.mark, 2.5);
  }
  for (const c of ann.closeouts) {
    const a = life(frame, c.f, c.f1, HOLD.closeout);
    if (!a) continue;
    ctx.globalAlpha = 0.9 * a;
    // The defender's tracked run, coloured as far as he has got (his start and end spots if he is untracked). Solid
    // since 2026-12-03 (owner).
    if (pathOf(k, c.def, c.f, c.f1).length >= 2) routeArrow(k, c.def, c.f, c.f1, def.mark, 2.5);
    else arrow(k, c.x0, c.y0, c.x1, c.y1, def.mark, 2.5, false);
  }
  for (const s of ann.screens) {
    const a = life(frame, s.f - HOLD.screenBefore, s.f, HOLD.screenAfter);
    if (!a) continue;
    ctx.globalAlpha = a;
    const [ux, uy] = screenHeading(k, s);
    // The playbook's screen: the stem runs along the screener's path into his spot, ending in a bar across it.
    const wx = s.x + 1.1 * ux, wy = s.y + 1.1 * uy, half = 1.5, tail = 3.2;
    ctx.lineCap = "round";
    for (const [w, color] of [[6.5, "rgba(11,14,20,.5)"], [4, off.mark]] as const) {
      ctx.beginPath();
      ctx.moveTo(X(k, s.x - tail * ux), Y(k, s.y - tail * uy)); ctx.lineTo(X(k, wx), Y(k, wy));
      ctx.moveTo(X(k, wx - half * uy), Y(k, wy + half * ux)); ctx.lineTo(X(k, wx + half * uy), Y(k, wy - half * ux));
      ctx.lineWidth = w;
      ctx.strokeStyle = color;
      ctx.stroke();
    }
  }
  ctx.globalAlpha = 1;

  for (const s of ann.shots) {
    if (s.f > frame) continue;
    const color = CONTEST_COLORS[s.cl ?? ""] ?? COLORS.muted, cx = X(k, s.x), cy = Y(k, s.y);
    const rad = clamp(0.8 * k.L.s, 5, 9);
    ctx.beginPath();
    ctx.arc(cx, cy, rad, 0, 2 * Math.PI);
    if (s.made) {
      ctx.fillStyle = color;
      ctx.fill();
      ctx.lineWidth = 1.5;
      ctx.strokeStyle = "rgba(11,14,20,.8)";
      ctx.stroke();
    } else {
      ctx.lineWidth = 5.5;
      ctx.strokeStyle = "rgba(11,14,20,.7)";
      ctx.stroke();
      ctx.lineWidth = 3;
      ctx.strokeStyle = color;
      ctx.stroke();
    }
  }
  for (const fo of ann.fouls) {
    if (fo.x == null || fo.y == null) continue;
    const a = life(frame, fo.f, fo.f + HOLD.foul, HOLD.foul);
    if (!a) continue;
    ctx.globalAlpha = a;
    cross(k, fo.x, fo.y, 5.5, "#F5B02E");
  }
  for (const rb of ann.rebounds) {
    if (rb.f > frame || rb.x == null || rb.y == null) continue;
    ctx.globalAlpha = life(frame, rb.f, rb.f + HOLD.faded, HOLD.faded) * 0.45 + 0.55;
    const kit = kitOf(play, rb.def ? "def" : "off");
    letter(k, rb.x, rb.y, "R", kit.fill, kit.ink);
  }
  for (const t of ann.turnovers) {
    if (t.f > frame || t.x == null || t.y == null) continue;
    ctx.globalAlpha = life(frame, t.f, t.f + HOLD.faded, HOLD.faded) * 0.45 + 0.55;
    letter(k, t.x, t.y, "TO", LOST, "#FFFFFF");
  }
  ctx.globalAlpha = 1;
}

function activeMatchups(k: Ctx) {
  return (k.play.ann?.matchups ?? []).filter((m) => m.f <= k.frame && k.frame <= m.f1);
}

function drawDefenseUnder(k: Ctx): void {
  const { ctx } = k, def = kitOf(k.play, "def");
  ctx.save();
  // Thicker since 2026-12-03 (owner); the gap itself is labelled at the midpoint over the dots (drawDefenseOver).
  ctx.setLineDash([6, 4]);
  ctx.lineWidth = 2.6;
  ctx.strokeStyle = withAlpha(def.mark, 0.7);
  for (const m of activeMatchups(k)) {
    const a = k.spots.get(m.def), b = k.spots.get(m.off);
    if (!a || !b) continue;
    ctx.beginPath();
    ctx.moveTo(X(k, a.x), Y(k, a.y));
    ctx.lineTo(X(k, b.x), Y(k, b.y));
    ctx.stroke();
  }
  ctx.restore();
}

function drawQualityUnder(k: Ctx): void {
  const { ctx } = k;
  ctx.save();
  ctx.setLineDash([3, 3]);
  for (const s of k.spots.values()) {
    const err = s.p.e[k.c.i0];
    if (Number.isNaN(err)) continue;
    const rad = err * k.L.s;
    if (rad <= k.r + 1) continue;   // inside the dot
    ctx.beginPath();
    ctx.arc(X(k, s.x), Y(k, s.y), rad, 0, 2 * Math.PI);
    ctx.fillStyle = "rgba(11,14,20,.035)";
    ctx.fill();
    ctx.lineWidth = 1;
    ctx.strokeStyle = "rgba(11,14,20,.3)";
    ctx.stroke();
  }
  ctx.restore();
}

/** The ball's path over the last HOLD.ball frames: drawn with Player trails (draw.ts) since 2026-12-03. */
export function drawBallTrail(k: Ctx): void {
  const { ctx, play, c } = k;
  ctx.save();
  for (let back = HOLD.ball; back >= 1; back--) {
    const i = c.i0 - back;
    if (i < 0 || play.frames[c.i0] - play.frames[i] !== back) continue;
    const x = play.ball.x[i], y = play.ball.y[i], z = play.ball.z[i];
    if (Number.isNaN(x) || Number.isNaN(y)) continue;
    const size = clamp(0.55 * k.L.s, 4.5, 10) * (1 + clamp(Number.isNaN(z) ? 0 : z, 0, 20) / 10);
    ctx.globalAlpha = 0.35 * (1 - back / (HOLD.ball + 1));
    ctx.beginPath();
    ctx.arc(X(k, x), Y(k, y), 0.7 * size, 0, 2 * Math.PI);
    ctx.fillStyle = COLORS.ball;
    ctx.fill();
  }
  ctx.restore();
}

/** Every player's position at the last shot's release (Rebounding Roles), so the crash and the retreat read from
 * where each player started. */
function drawGhostsUnder(k: Ctx): void {
  const { ctx, play, frame } = k;
  // Every player at the last shot's release, through the flight and until play goes on (a rebound, the next touch or
  // any other event after the shot), at most six seconds on; then gone within a third of a second.
  const shot = lastShot(play, frame);
  const ga = shot ? life(frame, shot.f, ghostEnd(play, shot), 8) : 0;
  if (shot && ga) {
    ctx.save();
    ctx.setLineDash([3, 3]);
    for (const g of shot.ghosts) {
      const p = playerOf(play, g.pid);
      if (!p) continue;
      const kit = kitOf(play, p.role), gx = X(k, g.x), gy = Y(k, g.y);
      ctx.globalAlpha = 0.7 * ga;
      ctx.beginPath();
      ctx.arc(gx, gy, 0.8 * k.r, 0, 2 * Math.PI);
      ctx.fillStyle = withAlpha(kit.fill, 0.18);
      ctx.fill();
      ctx.lineWidth = 1.6;
      ctx.strokeStyle = kit.mark;
      ctx.stroke();
      ctx.fillStyle = kit.mark;
      ctx.font = `700 ${Math.round(0.75 * k.r)}px ${font()}`;
      ctx.textAlign = "center";
      ctx.textBaseline = "middle";
      ctx.fillText(p.jersey, gx, gy + 0.5);
    }
    ctx.restore();
  }
}

/** Everything drawn under the player dots. */
export function drawAnnotationsUnder(k: Ctx, o: AnnSections): void {
  if (!k.play.ann) {
    if (o.quality) drawQualityUnder(k);
    return;
  }
  if (o.quality) drawQualityUnder(k);
  if (o.defense) drawDefenseUnder(k);
  if (o.events) drawEventsUnder(k);
  if (o.glass) drawGhostsUnder(k);
}

// ---- over the players ----------------------------------------------------------------------------

/** A small pill beside a dot, like an exponent: openness, help, switch. */
function script(k: Ctx, s: Spot, text: string, ink: string, left = false, below = false): void {
  const { ctx, r } = k, size = 9;
  ctx.font = `700 ${size}px ${font()}`;
  const w = ctx.measureText(text).width + 7, h = size + 4;
  const cx = X(k, s.x), cy = Y(k, s.y) + (below ? 0.82 : -0.82) * r;
  const x0 = left ? cx - 0.62 * r - w : cx + 0.62 * r;
  ctx.beginPath();
  ctx.roundRect(x0, cy - h / 2, w, h, h / 2);
  ctx.fillStyle = withAlpha(COLORS.panel, 0.92);
  ctx.fill();
  ctx.lineWidth = 1;
  ctx.strokeStyle = ink;
  ctx.stroke();
  ctx.fillStyle = ink;
  ctx.textAlign = "center";
  ctx.textBaseline = "middle";
  ctx.fillText(text, x0 + w / 2, cy + 0.5);
}

// Under each screen marker: its name (events) and the coverage called (defense).
function drawScreenTags(k: Ctx, names: boolean, coverage: boolean): void {
  const { ctx, play, frame, r } = k, def = kitOf(play, "def");
  for (const s of play.ann!.screens) {
    const a = life(frame, s.f - HOLD.screenBefore, s.f, HOLD.screenAfter);
    if (!a) continue;
    ctx.globalAlpha = a;
    const cx = X(k, s.x);
    let cy = Y(k, s.y) + r + 9;
    if (names) { tag(ctx, cx, cy, SCREEN_NAMES[s.kind], COLORS.ink, 10); cy += 16; }
    const cov = coverage ? coverageText(s) : "";
    if (cov) tag(ctx, cx, cy, cov, def.text, 10);
  }
  ctx.globalAlpha = 1;
}

function drawEventsOver(k: Ctx, glassOn: boolean): void {
  const { ctx, play, frame, r } = k, ann = play.ann!;
  // A crash already tagged "Crash" by the rebounding roles (glassOn) is not tagged again.
  const crashing = (pid: number, shotF: number) => glassOn && (ann.glass ?? []).some((g) => g.f === shotF && g.pid === pid && (g.role === "crash" || g.role === "follow"));
  const def = kitOf(play, "def");
  for (const d of ann.drives) {
    const a = life(frame, d.f, d.f1, HOLD.drive);
    if (!a) continue;
    ctx.globalAlpha = a;
    // Just "Drive" (owner, 2026-11-30): direction and blow-by are on the action card.
    const [ex, ey] = routeNow(k, d.pid, d.f, d.f1, [d.x1, d.y1]);
    tag(ctx, X(k, ex), Y(k, ey) - r - 10, "Drive", COLORS.ink, 10);
  }
  for (const c of ann.cuts ?? []) {
    const a = life(frame, c.f, c.f1, HOLD.cut);
    if (!a || (c.crash != null && crashing(c.pid, c.crash))) continue;
    const at = routeNow(k, c.pid, c.f, c.f1, [NaN, NaN]);
    if (Number.isNaN(at[0])) continue;
    ctx.globalAlpha = a;
    tag(ctx, X(k, at[0]), Y(k, at[1]) - r - 10, cutTag(c), COLORS.ink, 10);
  }
  for (const c of ann.closeouts) {
    const a = life(frame, c.f, c.f1, HOLD.closeout);
    if (!a) continue;
    ctx.globalAlpha = a;
    // Just "Closeout" (owner, 2026-12-03): the distances and what followed are on the action card. It rides under
    // the defender's dot from the start of the closeout to its end, then stays at his end spot while it fades.
    const at = routeNow(k, c.def, c.f, c.f1, [c.x1, c.y1]);
    tag(ctx, X(k, at[0]), Y(k, at[1]) + r + 9, "Closeout", def.text, 10);
  }
  ctx.globalAlpha = 1;
}

function drawDefenseOver(k: Ctx, handler: number | null): void {
  const { ctx, play, frame, r } = k, def = kitOf(play, "def");
  const active = activeMatchups(k);
  const all = play.ann?.matchups ?? [];
  // Switches: a defender whose assignment changed in the last moment and a half.
  for (const m of active) {
    if (frame - m.f > HOLD.switch) continue;
    const before = all.find((b) => b.def === m.def && b.off !== m.off && b.f1 >= m.f - 2 && b.f1 <= m.f && b.f < m.f);
    const s = k.spots.get(m.def);
    if (before && s) script(k, s, "SW", "#F5B02E", true);
  }
  // Help: a defender well away from his man and near the ball or in the paint.
  const ball = handler != null ? k.spots.get(handler) : undefined;
  for (const m of active) {
    if (m.off === handler) continue;
    const d = k.spots.get(m.def), man = k.spots.get(m.off);
    if (!d || !man) continue;
    const away = Math.hypot(d.x - man.x, d.y - man.y);
    const nearBall = ball ? Math.hypot(d.x - ball.x, d.y - ball.y) < 9 : false;
    if (away > 10 && (nearBall || inPaint(d.x, d.y))) script(k, d, "Help", def.text, true);
  }
  // The shot's closest defender is marked on his gap box instead (drawGapsOver; no ring or distance tag since
  // 2026-12-03, owner).
}

// Each matchup line's gap, in a small square box at its midpoint (owner, 2026-12-03). Drawn last, after the speeds,
// so a speed pill never hides a gap.
// From a shot's release until HOLD.closest frames after, the shot's closest defender (SkillCorner's closestDefId) has
// his box edged and his number coloured in the shot's contest colour (owner, 2026-12-03, in place of a ring and a
// distance tag): the box on his matchup line when he is guarding the shooter, else a box of its own on the
// line from him to the shooter (a help defender's contest). The number stays the live tracked gap.
function drawGapsOver(k: Ctx): void {
  const def = kitOf(k.play, "def");
  const shot = lastShot(k.play, k.frame);
  const live = shot && shot.defId != null && k.frame - shot.f <= HOLD.closest ? shot : null;
  const tone = live ? CONTEST_COLORS[live.cl ?? ""] ?? CONTEST_COLORS[contestOf(live.defDist ?? Infinity)] : undefined;
  const box = (a: Spot, b: Spot, edge: string, ink?: string) =>
    gapBox(k, (X(k, a.x) + X(k, b.x)) / 2, (Y(k, a.y) + Y(k, b.y)) / 2, `${Math.hypot(a.x - b.x, a.y - b.y).toFixed(1)}'`, edge, ink);
  let marked = false, shown = 0;
  for (const m of activeMatchups(k)) {
    const a = k.spots.get(m.def), b = k.spots.get(m.off);
    if (!a || !b) continue;
    const hot = !!live && m.def === live.defId && m.off === live.pid;
    marked ||= hot;
    shown++;
    box(a, b, hot ? tone! : def.mark, hot ? tone : undefined);
  }
  // A help defender's own box goes when the matchup boxes go (owner, 2026-12-04), not 2 s after the release.
  if (live && !marked && shown) {
    const a = k.spots.get(live.defId!), b = k.spots.get(live.pid);
    if (a && b) box(a, b, tone!, tone);
  }
}

/** A gap in a small square-cornered box, centred on (x, y) px, edged in `edge`, its number in `ink` (the page's ink
 * by default). A coloured edge is drawn a touch heavier. */
function gapBox(k: Ctx, x: number, y: number, text: string, edge: string, ink?: string): void {
  const { ctx } = k, size = 9;
  ctx.font = `700 ${size}px ${font()}`;
  const w = ctx.measureText(text).width + 6, h = size + 5;
  ctx.fillStyle = withAlpha(COLORS.panel, 0.92);
  ctx.fillRect(x - w / 2, y - h / 2, w, h);
  ctx.lineWidth = ink ? 1.5 : 1;
  ctx.strokeStyle = edge;
  ctx.strokeRect(x - w / 2, y - h / 2, w, h);
  ctx.fillStyle = ink ?? COLORS.ink;
  ctx.textAlign = "center";
  ctx.textBaseline = "middle";
  ctx.fillText(text, x, y + 0.5);
}

// Player Speeds (owner, 2026-12-03, in place of each attacker's gap to his nearest defender): every player's speed in
// ft/s, lightly smoothed (motion.ts), in a pill touching the lower left of his dot.
function drawSpeedsOver(k: Ctx): void {
  const { play, c } = k, m = motion(play);
  for (const s of k.spots.values()) {
    const at = play.players.indexOf(s.p);
    const v = at >= 0 ? m.speed[at][c.i0] : NaN;
    if (!Number.isNaN(v)) script(k, s, `${v.toFixed(1)} ft/s`, COLORS.ink, true, true);
  }
}

// Rebounding roles: from release until a second after the flight ends, a tag over each attacker, and "Box Out" over
// each defender who got between an attacker and the hoop; a role read mostly from extrapolated positions (under half
// the window on camera) ends in "?".
export const GLASS_NAMES: Record<string, string> = { crash: "Crash", back: "Retreat", safety: "Safety", hold: "Hold", follow: "Follows", shooter: "" };
const GLASS_COLORS: Record<string, string> = { crash: "#FFB547", follow: "#FFB547", back: "#7FB2FF", safety: "#B8C2D6", hold: "#93A0B8" };
function drawGlassOver(k: Ctx): void {
  const { ctx, play, frame, r } = k, ann = play.ann!;
  const def = kitOf(play, "def");
  // Players already tagged above their dot by a drive or a cut get the role one line higher.
  const busy = new Set<number>();
  for (const d of ann.drives) if (life(frame, d.f, d.f1, HOLD.drive)) busy.add(d.pid);
  // (A crash's cut tag gives way to the role tag, drawEventsOver, so it does not count.)
  const crasher = (c: AnnCut) => c.crash != null && (ann.glass ?? []).some((g) => g.f === c.crash && g.pid === c.pid && (g.role === "crash" || g.role === "follow"));
  for (const c of ann.cuts ?? []) if (life(frame, c.f, c.f1, HOLD.cut) && !crasher(c)) busy.add(c.pid);
  for (const g of ann.glass ?? []) {
    const a = life(frame, g.f, g.f1, 25);
    const name = GLASS_NAMES[g.role];
    if (!a || !name) continue;
    const s = k.spots.get(g.pid);
    if (!s) continue;
    ctx.globalAlpha = a;
    const text = `${name}${(g.seen ?? 1) < 0.5 ? "?" : ""}`;
    tag(ctx, X(k, s.x), Y(k, s.y) - r - (busy.has(g.pid) ? 26 : 10), text, GLASS_COLORS[g.role] ?? COLORS.ink, 10);
  }
  const boxers = new Map<number, number>();
  for (const g of ann.glass ?? []) {
    if (g.boxer == null) continue;
    // From when the attacker stalled at his boxer to the end of the box-out window (glass.R).
    const a = life(frame, g.bf ?? g.f1, g.b1 ?? g.f1 + 25, 12);
    if (a) boxers.set(g.boxer, Math.max(a, boxers.get(g.boxer) ?? 0));
  }
  for (const [pid, a] of boxers) {
    const s = k.spots.get(pid);
    if (!s) continue;
    ctx.globalAlpha = a;
    tag(ctx, X(k, s.x), Y(k, s.y) - r - 10, "Box Out", def.text, 10);
  }
  ctx.globalAlpha = 1;
}

/** Everything drawn over the player dots. */
export function drawAnnotationsOver(k: Ctx, o: AnnSections, handler: number | null): void {
  if (k.play.ann) {
    if (o.events || o.defense) drawScreenTags(k, o.events, o.defense);
    if (o.events) drawEventsOver(k, o.glass);
    if (o.glass) drawGlassOver(k);
    if (o.defense) drawDefenseOver(k, handler);
  }
  if (o.tracking) drawSpeedsOver(k);
  if (k.play.ann && o.defense) drawGapsOver(k);
}

export function annContext(ctx: CanvasRenderingContext2D, L: Layout, play: Play, c: Cursor, r: number, spots: Spot[]): Ctx {
  return { ctx, L, play, c, frame: play.frames[c.i0] + c.t, r, spots: new Map(spots.map((s) => [s.p.id, s])) };
}
