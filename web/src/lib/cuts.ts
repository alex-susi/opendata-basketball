// Cuts: off-ball runs by an attacker, found from the tracking at export (web/scripts/cuts.R, where the rules are)
// and delivered as `ann.cuts`. SkillCorner marks only the cuts that use an off-ball screen; basket cuts without a
// screen are found from the tracking. Kinds:
//   basket   toward the hoop without a screen
//   in       through an off-ball screen, finishing closer to the basket (a curl, a back screen, ...)
//   out      through an off-ball screen, finishing further from it (a pin-down, a flare, ...)
//   roll     the screener of a pick diving toward the basket after his screen
//   pop      the screener of a pick moving out to mid-range or the arc after his screen instead of rolling
//   slip     a roll by a screener who never stopped to set the screen
// A roll, pop or slip is named as such on the card, the timeline and the court (owner, 2026-12-03). A basket cut by the
// screener over the same run was folded into it at export, so a dive is one event, not two. Every kind has the same card
// rows (context.ts cutLines).
// A cut that starts while a shot is in the air (or just after it comes down) is a crash on the offensive glass: it is
// called "Crash" on the card, the timeline and the court, and `crash` holds that shot's release frame. A screener's run
// is never a crash.
// Run on decode: adds a "cut" event per cut to the play's timeline. Pure, so the tests can run it.

import type { AnnCut, AnnScreen, Play, PlayEvent } from "./types";

/** The screener's runs after a pick. */
export const SCREENER_RUNS = new Set<AnnCut["kind"]>(["roll", "pop", "slip"]);
/** The name of a cut on its card, the timeline and the court: "Cut" for every off-ball cut, whatever its kind (owner,
 * 2026-11-28; the kind and direction are on the card), "Roll", "Pop" or "Slip" for a screener's run (2026-12-03),
 * "Crash" for a crash. */
const CUT_NAME: Record<AnnCut["kind"], string> = { basket: "Cut", in: "Cut", out: "Cut", roll: "Roll", pop: "Pop", slip: "Slip" };
export const cutTitle = (c: AnnCut): string => (c.crash != null ? "Crash" : CUT_NAME[c.kind]);
export const cutShort = cutTitle;
/** The pick a roll, pop or slip comes off: that screener's first pick inside the run (it starts at the pick frame, or
 * earlier for a slip already under way). */
export const pickOfRun = (play: Play, c: AnnCut): AnnScreen | undefined =>
  !SCREENER_RUNS.has(c.kind) ? undefined
    : (play.ann?.screens ?? []).filter((s) => s.kind === "pick" && s.scr === c.pid && s.f >= c.f && s.f <= c.f1).sort((a, b) => a.f - b.f)[0];
export const cutTag = cutTitle;

// Frames around a shot's flight in which a cut counts as a crash: from just before the release (crashers often leave
// as the shooter rises) to half a second after the shot ends.
const CRASH_BEFORE = 5, CRASH_AFTER = 12;

/** The release frame of the shot whose flight a cut starts in, or undefined. The shooter's own cut that ends in his
 * shot (starting before the release) is not a crash. */
export function crashShot(play: Play, c: AnnCut): number | undefined {
  return play.ann?.shots.find((s) => c.f >= s.f - CRASH_BEFORE && c.f <= s.f1 + CRASH_AFTER && (c.pid !== s.pid || c.f >= s.f))?.f;
}

export function addCutEvents(play: Play): void {
  if (!play.ann?.cuts?.length) return;
  // A cut near the edge of the viewing window can belong to the neighbouring possession: keep this offense's only.
  const cuts = (play.ann.cuts = play.ann.cuts.filter((c) => play.players.find((q) => q.id === c.pid)?.role === "off"));
  for (const c of cuts) c.crash = SCREENER_RUNS.has(c.kind) ? undefined : crashShot(play, c);
  const events: PlayEvent[] = cuts.map((c) => {
    const p = play.players.find((q) => q.id === c.pid);
    return { f: c.f, kind: "cut", label: `${cutTitle(c)}: ${p ? `#${p.jersey} ${p.last}` : "unknown"}`, short: cutShort(c), who: p?.last ?? null };
  });
  play.events = [...play.events, ...events].sort((x, y) => x.f - y.f);
}
