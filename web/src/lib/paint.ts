// Paint touches (owner, 2026-12-03): an attacker with the ball in the painted key or the restricted area, the
// SkillCorner regions "key" and "ra" (regions.ts). Found on decode from the tracking: one per touch (play.touches),
// at the first frame of the touch where the ball handler has been in the paint for MIN_IN frames running. Each is a
// "paint" event, drawn as a paintbrush on the trace panel and the folded strip, with a hover card (ActionCard.svelte):
//   Got There By     how he came to have the ball in the paint, the first that fits:
//                      Offensive Rebound  his touch starts at his offensive rebound
//                      Post-up            a post-up of his starts in the touch before he reaches the paint
//                      Drive              a drive of his is under way as he reaches it
//                      Pass               he caught it in the paint (reached within CAUGHT frames of the touch's start)
//                      Dribble            he dribbled in
//   Passer           the teammate whose pass started the touch, if any
//   Deepest Spot     Restricted Area if he got into it during the touch, else Key
//   Time in Paint    his frames in the paint during the touch, in seconds
//   Defense          the nearest defender and how many defenders stood in the paint as he reached it
//   After            his first shot, pass, handoff, turnover or foul in the touch from then on (a drive under way is
//                    not counted again) and how long after reaching the paint it came
//   Kick-Out         that first action is a pass out to a teammate on the perimeter: at the catch he is beyond the arc
//                    or no more than KICK_INSIDE ft inside it (shooters often catch a step in and settle on the line),
//                    or he shoots a three off that catch (owner, 2026-12-03, after a kick-out caught 1.2 ft inside the
//                    arc and shot from the corner read "No")
// Time in Paint counts every frame he spent in the paint during the touch, before and after his next action and across
// steps out and back in; Paint to Next is the clock from first reaching the paint to his next action.
// Pure, so the tests can run it.

import { head, nameOf, type Line } from "./context";
import { frameIndex } from "./context";
import { courtRegion, isThree, lineGap } from "./regions";
import { firstAction, openAt } from "./passes";
import type { AnnPass, Play, PlayEvent, Touch } from "./types";

const FPS = 25;
/** Frames in a row in the paint before a touch counts (a toe over the line for a frame or two does not). */
const MIN_IN = 3;
/** Reaching the paint this soon after the touch starts means he caught it there. */
const CAUGHT = 6;
/** An offensive rebound this close to the touch's start begins it. */
const REB_NEAR = 12;
/** A pass ending this close to the touch's start began it. */
const PASS_NEAR = 12;
/** A kick-out's receiver may catch it this far inside the arc (ft). */
const KICK_INSIDE = 4;
/** A three this soon after the catch (frames) is shot off it. */
const KICK_SHOT = 75;

export interface PaintTouch {
  /** The first frame in the paint (the event's frame) and the touch. */
  f: number; pid: number; t: Touch;
  /** Frames he spent in the paint during the touch, and whether he got into the restricted area. */
  frames: number; deep: boolean;
}

const regionOf = (x: number, y: number): string | null => (Number.isNaN(x) || Number.isNaN(y) ? null : courtRegion(x, y));
const inPaint = (r: string | null) => r === "key" || r === "ra";

const cache = new WeakMap<Play, PaintTouch[]>();

/** The play's paint touches, one per touch at most, the offense's only. */
export function paintTouches(play: Play): PaintTouch[] {
  const hit = cache.get(play);
  if (hit) return hit;
  const out: PaintTouch[] = [];
  for (const t of play.touches) {
    const me = play.players.find((q) => q.id === t.pid);
    if (!me || me.role !== "off") continue;
    // run: frames in a row in the paint; runRa: any of them in the restricted area (before the touch counts).
    let run = 0, runRa = false, first = -1, frames = 0, deep = false;
    for (let i = frameIndex(play, t.f0); i < play.frames.length && play.frames[i] <= t.f1; i++) {
      if (play.frames[i] < t.f0) continue;
      const r = regionOf(me.x[i], me.y[i]);
      if (!inPaint(r)) {
        run = 0;
        runRa = false;
        continue;
      }
      run++;
      runRa ||= r === "ra";
      if (first >= 0) {
        frames++;
        deep ||= r === "ra";
      } else if (run === MIN_IN) {
        first = i - MIN_IN + 1;
        frames = MIN_IN;
        deep = runRa;
      }
    }
    if (first >= 0) out.push({ f: play.frames[first], pid: t.pid, t, frames, deep });
  }
  cache.set(play, out);
  return out;
}

export function addPaintEvents(play: Play): void {
  const events: PlayEvent[] = paintTouches(play).map((pt) => {
    const p = play.players.find((q) => q.id === pt.pid);
    return { f: pt.f, kind: "paint", label: `Paint Touch: ${p ? `#${p.jersey} ${p.last}` : "unknown"}`, short: "Paint", who: p?.last ?? null };
  });
  if (events.length) play.events = [...play.events, ...events].sort((x, y) => x.f - y.f);
}

/** The paint touch behind a "paint" event (its frame and the player's last name). */
export const paintAt = (play: Play, f: number, who: string | null): PaintTouch | undefined =>
  paintTouches(play).find((pt) => pt.f === f && play.players.find((q) => q.id === pt.pid)?.last === who);

/** How he came to have the ball in the paint, and the passer when a pass began the touch. */
function gotThere(play: Play, pt: PaintTouch): { how: string; passer?: number } {
  const ann = play.ann, t = pt.t;
  const pass = ann?.passes.find((p) => p.to === pt.pid && !p.lost && Math.abs(p.f1 - t.f0) <= PASS_NEAR);
  if (ann?.rebounds.some((r) => !r.def && !r.team && r.pid === pt.pid && Math.abs(r.f - t.f0) <= REB_NEAR)) return { how: "Offensive Rebound" };
  if (ann?.solos?.some((s) => s.kind === "post" && s.pid === pt.pid && s.f >= t.f0 - 5 && s.f <= pt.f)) return { how: "Post-up", passer: pass?.pid };
  if (ann?.drives.some((d) => d.pid === pt.pid && d.f <= pt.f + 3 && d.f1 >= pt.f - 3)) return { how: "Drive", passer: pass?.pid };
  if (pt.f - t.f0 <= CAUGHT) return { how: "Pass", passer: pass?.pid };
  return { how: "Dribble", passer: pass?.pid };
}

/** Whether a pass is a kick-out: caught on the perimeter (beyond the arc or within KICK_INSIDE ft inside it, tracked
 * at the catch) or shot as a three off the catch. */
export function kickOut(play: Play, p: AnnPass): boolean {
  if (p.lost || p.to == null) return false;
  const shotOff = play.ann?.shots.some((s) => s.pid === p.to && s.three && s.f >= p.f1 && s.f <= p.f1 + KICK_SHOT);
  if (shotOff) return true;
  const to = play.players.find((q) => q.id === p.to);
  const j = frameIndex(play, p.f1);
  if (!to || Math.abs(play.frames[j] - p.f1) > 2 || Number.isNaN(to.x[j])) return false;
  const x = to.x[j], y = to.y[j];
  return isThree(x, y) || lineGap(x, y) <= KICK_INSIDE;
}

/** The paint touch card: how he got there, then the defense as he reached the paint, then what he did with it. */
export function paintCardLines(play: Play, pt: PaintTouch): Line[] {
  const g = gotThere(play, pt);
  const top: Line[] = [
    { k: "Got There By", v: g.how },
    { k: "Passer", v: g.passer != null ? nameOf(play, g.passer) : "–" },
    { k: "Deepest Spot", v: pt.deep ? "Restricted Area" : "Key" },
    { k: "Time in Paint (s)", v: (pt.frames / FPS).toFixed(1) },
  ];
  const i = frameIndex(play, pt.f);
  const crowd = play.players.filter((q) => q.role !== "off" && inPaint(regionOf(q.x[i], q.y[i]))).length;
  const near = openAt(play, pt.pid, pt.f);
  const defense: Line[] = [
    { k: "Closest Defender (ft)", v: near == null ? "–" : near.toFixed(1) },
    { k: "Defenders in Paint", v: String(crowd) },
  ];
  const next = firstAction(play, pt.pid, pt.f, pt.t.f1 + 3, false);
  const kick = next?.pass ? kickOut(play, next.pass) : false;
  const after: Line[] = [
    { k: "Next Action", v: next?.what ?? "Held" },
    { k: "Paint to Next (s)", v: next ? Math.max(0, (next.f - pt.f) / FPS).toFixed(1) : "–" },
    { k: "Kick-Out", v: kick ? "Yes" : "No" },
  ];
  return [...top, head("Defense"), ...defense, head("After"), ...after];
}
