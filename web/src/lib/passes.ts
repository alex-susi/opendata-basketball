// Passes on the timeline (owner, 2026-12-03): each of the offense's passes (ann.passes, SkillCorner's passes table) is
// added on decode as a "pass" event, drawn as a pass icon on the trace panel and the folded strip, with a hover card
// (ActionCard.svelte). The card's figures not in the passes table are read from the tracking and the other annotations:
//   touch time     from the start of the passer's touch (play.touches) to the release
//   flight         release (passes.startFrame) to the catch (passes.endFrame)
//   distance       the ball's straight-line travel over the flight (tracking), else passer to receiver at the release
//   pass speed     that distance over the flight time
//   max height     the ball's highest point in flight (tracking)
//   bounce         the ball comes within BOUNCE_Z ft of the floor in mid-flight
//   lob            the ball goes above LOB_Z ft (higher than the rim)
//   cross-court    passer and receiver on opposite sides of the court at the release, at least CROSS_Y ft apart
//   next action    the receiver's first shot, pass, drive, handoff, turnover or foul in the touch that starts at the catch,
//                  named alone ("Pass", "Handoff", not who it went to) so the card stays narrow (owner, 2026-12-03)
//   potential ast  the receiver shoots within 3 s of the catch in that touch (SkillCorner's assist opportunity)
//   assist         that shot made, marked assisted, with this passer as the shot's passer
// Pure, so the tests can run it.

import { head, nameOf, type Line } from "./context";
import { frameIndex } from "./context";
import type { AnnPass, AnnShot, Play, PlayEvent } from "./types";

const FPS = 25;
const BOUNCE_Z = 1.2, LOB_Z = 11, CROSS_Y = 25;
/** The catch's touch may start a few frames either side of the pass's end. */
const CATCH_EARLY = 3, CATCH_LATE = 12;
/** A potential assist: the receiver shoots within this many seconds of the catch. */
const AO_SECS = 3;

const fmt = (v: number | null | undefined, digits = 1): string => (v == null || Number.isNaN(v) ? "–" : v.toFixed(digits));

export function addPassEvents(play: Play): void {
  const passes = play.ann?.passes;
  if (!passes?.length) return;
  // Only the offense's passes (a pass near the edge of the window can belong to the neighbouring possession).
  const own = passes.filter((p) => play.players.find((q) => q.id === p.pid)?.role === "off");
  const events: PlayEvent[] = own.map((p) => {
    const by = play.players.find((q) => q.id === p.pid);
    const to = p.to != null ? play.players.find((q) => q.id === p.to) : undefined;
    const who = (q: typeof by) => (q ? `#${q.jersey} ${q.last}` : "unknown");
    return { f: p.f, kind: "pass", label: `Pass: ${who(by)}${p.lost ? " (intercepted)" : ` to ${who(to)}`}`, short: "Pass", who: by?.last ?? null };
  });
  play.events = [...play.events, ...events].sort((x, y) => x.f - y.f);
}

/** The pass behind a "pass" event (same release frame). */
export const passAt = (play: Play, f: number): AnnPass | undefined => play.ann?.passes.find((p) => p.f === f);

/** The ball over the pass's flight, from the tracking: its travel (ft), highest and lowest mid-flight point. */
export function flight(play: Play, p: AnnPass): { dist: number | null; peak: number | null; low: number | null } {
  const i0 = frameIndex(play, p.f), i1 = frameIndex(play, p.f1);
  const { x, y, z } = play.ball;
  const dist = [x[i0], y[i0], x[i1], y[i1]].some(Number.isNaN) || Math.abs(play.frames[i0] - p.f) > 2 || Math.abs(play.frames[i1] - p.f1) > 2
    ? null : Math.hypot(x[i1] - x[i0], y[i1] - y[i0]);
  let peak = -Infinity, low = Infinity;
  for (let i = i0; i <= i1; i++) {
    if (Number.isNaN(z[i])) continue;
    peak = Math.max(peak, z[i]);
    if (i > i0 + 1 && i < i1 - 1) low = Math.min(low, z[i]);   // mid-flight only: not the release or the catch
  }
  return { dist, peak: Number.isFinite(peak) && peak < 40 ? peak : null, low: Number.isFinite(low) ? low : null };
}

/** The receiver's touch that starts at the catch. */
function catchTouch(play: Play, p: AnnPass) {
  if (p.to == null || p.lost) return undefined;
  return play.touches.find((t) => t.pid === p.to && t.f0 >= p.f1 - CATCH_EARLY && t.f0 <= p.f1 + CATCH_LATE);
}


export interface NextAction { what: string; f: number; shot?: AnnShot; pass?: AnnPass }

/** A player's first shot, pass, drive, handoff, turnover or foul from frame lo to hi, and when (frame). Each is named
 * alone ("Pass", not who it went to; "Shot", not its result). `drives` false leaves drives out (a paint touch is often one already). */
export function firstAction(play: Play, pid: number, lo: number, hi: number, drives = true): NextAction | null {
  const ann = play.ann;
  if (!ann) return null;
  const inside = (f: number) => f >= lo && f <= hi;
  const found: NextAction[] = [];
  // A shot reads just "Shot" (owner, 2026-12-03): the shot's own card has the result.
  for (const s of ann.shots) if (s.pid === pid && inside(s.f)) found.push({ what: "Shot", f: s.f, shot: s });
  for (const q of ann.passes) if (q.pid === pid && inside(q.f)) found.push({ what: "Pass", f: q.f, pass: q });
  if (drives) for (const d of ann.drives) if (d.pid === pid && inside(d.f)) found.push({ what: "Drive", f: d.f });
  for (const s of ann.screens) if (s.kind === "handoff" && s.scr === pid && inside(s.f)) found.push({ what: "Handoff", f: s.f });
  for (const x of ann.turnovers) if (x.pid === pid && inside(x.f)) found.push({ what: "Turnover", f: x.f });
  for (const x of ann.fouls) if (x.on === pid && inside(x.f)) found.push({ what: x.shooting ? "Fouled on the Shot" : "Fouled", f: x.f });
  found.sort((a, b) => a.f - b.f);
  return found[0] ?? null;
}

/** What the receiver did first in his touch after the catch, and when (frame). */
function nextAction(play: Play, p: AnnPass): NextAction | null {
  const t = catchTouch(play, p);
  return !t || p.to == null ? null : firstAction(play, p.to, t.f0, t.f1 + 3);
}

/** The nearest defender to a player at a frame, ft (tracking), or null when either is not tracked then. */
export function openAt(play: Play, pid: number, f: number): number | null {
  const i = frameIndex(play, f);
  if (Math.abs(play.frames[i] - f) > 2) return null;
  const me = play.players.find((q) => q.id === pid);
  if (!me || Number.isNaN(me.x[i])) return null;
  let best = Infinity;
  for (const q of play.players) {
    if (q.role === me.role || Number.isNaN(q.x[i])) continue;
    best = Math.min(best, Math.hypot(q.x[i] - me.x[i], q.y[i] - me.y[i]));
  }
  return Number.isFinite(best) ? best : null;
}

/** The pass card's player rows: the passer, then the receiver (or the defender who intercepted it). */
export function passRoles(play: Play, p: AnnPass): Line[] {
  return [
    { k: "Passer", v: nameOf(play, p.pid) },
    p.lost ? { k: "Intercepted By", v: p.stealer != null ? nameOf(play, p.stealer) : "–" } : { k: "Receiver", v: p.to != null ? nameOf(play, p.to) : "–" },
  ];
}

/** The pass card's groups. Pass: its kind and flight. Before: the passer's touch. After: the catch and what came of it. */
export function passCardLines(play: Play, p: AnnPass): Line[] {
  const fl = flight(play, p);
  const secs = (p.f1 - p.f) / FPS;
  const dist = fl.dist ?? (p.x0 != null && p.y0 != null && p.x1 != null && p.y1 != null ? Math.hypot(p.x1 - p.x0, p.y1 - p.y0) : null);
  const bounce = fl.low != null && fl.low < BOUNCE_Z;
  const lob = !bounce && fl.peak != null && fl.peak > LOB_Z;
  const cross = p.y0 != null && p.y1 != null && Math.sign(p.y0) !== Math.sign(p.y1) && Math.abs(p.y1 - p.y0) >= CROSS_Y;
  const pass: Line[] = [
    { k: "Type", v: bounce ? "Bounce" : lob ? "Lob" : "Air" },
    { k: "Cross-Court", v: p.y0 == null || p.y1 == null ? "–" : cross ? "Yes" : "No" },
    { k: "Distance (ft)", v: fmt(dist) },
    { k: "Flight Time (s)", v: secs > 0 ? secs.toFixed(2) : "–" },
    { k: "Pass Speed (ft/s)", v: dist != null && secs > 0 ? (dist / secs).toFixed(1) : "–" },
    { k: "Max Ball Height (ft)", v: fmt(fl.peak) },
  ];
  // The passer's touch: from when he got the ball to the release, and his dribbles in it.
  const t = play.touches.find((x) => x.pid === p.pid && x.f0 <= p.f && p.f <= x.f1 + 3);
  const dribbles = t ? (play.ann?.dribbles ?? []).filter((d) => d.pid === p.pid && d.f >= t.f0 && d.f <= p.f).length : null;
  const before: Line[] = [
    { k: "Touch Time (s)", v: t ? ((p.f - t.f0) / FPS).toFixed(1) : "–" },
    { k: "Dribbles", v: dribbles == null ? "–" : String(dribbles) },
    { k: "Closest Defender (ft)", v: fmt(openAt(play, p.pid, p.f)) },
  ];
  if (p.lost) return [head("Pass"), ...pass, head("Before the Pass"), ...before];
  const next = nextAction(play, p), catchF = catchTouch(play, p)?.f0 ?? p.f1;
  const shot = next?.shot;
  const ao = !!shot && (shot.f - catchF) / FPS <= AO_SECS;
  const after: Line[] = [
    { k: "Closest Defender (ft)", v: p.to != null ? fmt(openAt(play, p.to, p.f1)) : "–" },
    { k: "Next Action", v: next?.what ?? "Held" },
    { k: "Catch to Next (s)", v: next ? Math.max(0, (next.f - catchF) / FPS).toFixed(1) : "–" },
    { k: "Potential Assist", v: ao ? "Yes" : "No" },
    // An assist as the play-by-play credits it: a made shot marked assisted, with this passer.
    { k: "Assist", v: shot && shot.made && shot.assisted && shot.passer === p.pid ? "Yes" : "No" },
  ];
  return [head("Pass"), ...pass, head("Before the Pass"), ...before, head("After the Catch"), ...after];
}
