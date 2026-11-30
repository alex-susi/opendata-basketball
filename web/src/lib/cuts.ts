// Cuts: off-ball runs by an attacker, found from the tracking at export (web/scripts/cuts.R, where the rules are)
// and delivered as `ann.cuts`. SkillCorner marks only the cuts that use an off-ball screen; basket cuts without a
// screen are found from the tracking. Kinds:
//   basket   toward the hoop without a screen
//   in       through an off-ball screen, finishing closer to the basket (a curl, a back screen, ...)
//   out      through an off-ball screen, finishing further from it (a pin-down, a flare, ...)
//   pop      a pick-and-pop: the screener moving out to mid-range or the arc after his screen instead of rolling
// A cut that starts while a shot is in the air (or just after it comes down) is a crash on the offensive glass: it is
// called "Crash" on the card, the timeline and the court, and `crash` holds that shot's release frame.
// Run on decode: adds a "cut" event per cut to the play's timeline. Pure, so the tests can run it.

import type { AnnCut, Play, PlayEvent } from "./types";

/** The card's title and the event label: "Cut" for every cut, whatever its kind (owner, 2026-11-28), "Crash" for a
 * crash. The kind is on the card's Type and Direction rows. */
export const cutTitle = (c: AnnCut): string => (c.crash != null ? "Crash" : "Cut");
/** The timeline caption: "Cut" for every cut, "Pop" for a pick-and-pop, "Crash" for a crash. */
export const cutShort = (c: AnnCut): string => (c.crash != null ? "Crash" : c.kind === "pop" ? "Pop" : "Cut");
/** The tag on the court: just "Cut" (owner, 2026-11-30), the kind and direction being on the card. */
const CUT_TAG: Record<AnnCut["kind"], string> = { basket: "Cut", in: "Cut", out: "Cut", pop: "Pop" };
export const cutTag = (c: AnnCut): string => (c.crash != null ? "Crash" : CUT_TAG[c.kind]);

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
  for (const c of cuts) c.crash = crashShot(play, c);
  const events: PlayEvent[] = cuts.map((c) => {
    const p = play.players.find((q) => q.id === c.pid);
    return { f: c.f, kind: "cut", label: `${cutTitle(c)}: ${p ? `#${p.jersey} ${p.last}` : "unknown"}`, short: cutShort(c), who: p?.last ?? null };
  });
  play.events = [...play.events, ...events].sort((x, y) => x.f - y.f);
}
