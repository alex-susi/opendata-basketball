// Screen selection, recorded-coverage hiding and the forecast helpers of the Screen Coverage Prediction
// (lib/coverageView.svelte.ts, lib/coverage.ts; coverage product plan Phase 3).
import { beforeEach, describe, expect, it } from "vitest";
import { BALL_PARTS, BIG_PARTS, coverageSchemaOk, favorite, partSeries, readAt, stopFrames, stripPolygons, traceOf, type CoverageFile, type CoverageScreen } from "../src/lib/coverage";
import { covView, guardRecordedCoverage, rawCoverage, recordedPending, recordedVisible, selectedScreen, setMode, setStops } from "../src/lib/coverageView.svelte";
import { coverageText, screenLines } from "../src/lib/context";
import { live } from "../src/lib/viewer.svelte";
import type { AnnScreen, Play } from "../src/lib/types";

const pick = (f: number, extra: Partial<AnnScreen> = {}): AnnScreen =>
  ({ f, kind: "pick", x: 0, y: 0, scr: 2, use: 1, covUse: "over", covScr: "drop", ...extra });

// A possession with two picks 1.2 s apart (a re-screen) and a handoff.
function makePlay(): Play {
  return { id: "possession-1", ann: { screens: [pick(1000), pick(1030, { covUse: "switch", covScr: "switch" }), pick(1100, { kind: "handoff" })] } } as unknown as Play;
}

beforeEach(() => {
  covView.pinned = {};
  covView.revealed = {};
  covView.blind = null;
  setStops({});
  setMode("predict");
});

describe("selected screen", () => {
  it("follows the earliest window and keeps it through a re-screen", () => {
    const play = makePlay();
    expect(selectedScreen(play, 940)).toBeNull();              // 2.4 s before the first pick
    expect(selectedScreen(play, 960)?.pick.f).toBe(1000);       // −1.6 s
    const mid = selectedScreen(play, 1020)!;                    // both windows hold it, the nearer tag is the second
    expect(mid.pick.f).toBe(1000);
    expect(mid.other?.f).toBe(1030);
    expect(selectedScreen(play, 1026)?.pick.f).toBe(1000);      // still inside the first window (+1.04 s)
    expect(selectedScreen(play, 1039)?.pick.f).toBe(1030);      // the first window has ended (+1.56 s)
  });

  it("gives way to the next screen once the first screen's forecast has stopped", () => {
    const play = makePlay();
    setStops({ "possession-1:1000": 16 });                     // the handler passed at +0.64 s
    expect(selectedScreen(play, 1015)?.pick.f).toBe(1000);
    expect(selectedScreen(play, 1016)?.pick.f).toBe(1030);
    setStops({ "possession-1:1000": 16, "possession-1:1030": 0 }); // both stopped · the latest one shows why
    expect(selectedScreen(play, 1036)?.pick.f).toBe(1030);
  });

  it("keeps a pinned screen while scrubbing, even outside its window", () => {
    const play = makePlay();
    covView.pinned[play.id] = 1030;
    const s = selectedScreen(play, 1001)!;
    expect(s.pick.f).toBe(1030);
    expect(s.pinned).toBe(true);
    expect(selectedScreen(play, 5000)?.inWindow).toBe(false);
  });

  it("counts picks only", () => {
    expect(selectedScreen(makePlay(), 1000)?.count).toBe(2);
  });
});

describe("recorded coverage", () => {
  it("is hidden until revealed in Predict mode, everywhere it is read", () => {
    const play = guardRecordedCoverage(makePlay());
    const [a, b, h] = play.ann!.screens;
    expect(a.covUse).toBeUndefined();
    expect(b.covScr).toBeUndefined();
    expect(h.covUse).toBe("over");                              // handoffs keep theirs
    covView.revealed["possession-1:1000"] = true;
    expect(a.covUse).toBe("over");
    expect(b.covUse).toBeUndefined();                           // only the revealed screen
    expect(rawCoverage(b)).toEqual({ use: "switch", scr: "switch" });
  });

  it("shows throughout in Full review, except a screen under blind review", () => {
    const play = guardRecordedCoverage(makePlay());
    setMode("full");
    expect(play.ann!.screens[1].covUse).toBe("switch");
    covView.blind = "possession-1:1030";
    expect(recordedVisible("possession-1", 1030)).toBe(false);
    expect(play.ann!.screens[1].covUse).toBeUndefined();
    expect(play.ann!.screens[0].covUse).toBe("over");
  });
});

describe("forecast helpers", () => {
  const calls = ["over + show", "over + drop", "under + drop", "under + show", "switch"];
  const codes = ["eligible", "short_history", "players_missing", "other_possession", "after_stop"];
  // 89 frames from −2 s to +1.52 s. The first two frames are short of history, the last nine after the stop.
  const status = Array.from({ length: 89 }, (_, i) => (i < 2 ? 1 : i >= 80 ? 4 : 0));
  const series = (v: number) => status.map((c, i) => (c === 0 ? v + (i === 79 ? 1 : 0) : null));
  const file = { schema_version: 2, fps: 25, offsets: [-50, 38], calls, status_codes: codes, possessions: {} } as unknown as CoverageFile;
  const screen: CoverageScreen = { id: "p", f0: 1000, h: 1, s: 2, bd: 3, sd: 4, recorded: { call: "switch" }, stop: { t: 1.2, kind: "handler pass" },
    forecast: { p: [series(30), series(25), series(20), series(15), series(10)], status } };

  it("reads the frame's probabilities and status inside the window only", () => {
    expect(readAt(file, screen, 949)).toBeNull();
    expect(readAt(file, screen, 1039)).toBeNull();
    expect(readAt(file, screen, 950)).toMatchObject({ status: "short_history", pct: null });
    expect(readAt(file, screen, 952)!.pct).toEqual([30, 25, 20, 15, 10]);
    expect(readAt(file, screen, 1030)).toMatchObject({ status: "after_stop", pct: null, t: 1.2 });
    expect(readAt(file, screen, 1038)!.t).toBe(1.52);
  });

  it("stops the trace at the current frame and leaves out frames without a forecast", () => {
    expect(traceOf(file, screen, 960)).toHaveLength(9);
    expect(traceOf(file, screen, null)).toHaveLength(78);
    expect(traceOf(file, screen, 940)).toHaveLength(0);
  });

  it("refuses another schema and keys each screen's stop in frames", () => {
    expect(coverageSchemaOk(file)).toBe(true);
    expect(coverageSchemaOk({})).toBe(false);
    expect(coverageSchemaOk({ schema_version: 1 })).toBe(false);
    const withScreen = { ...file, possessions: { "possession-1": [screen] } } as CoverageFile;
    expect(stopFrames(withScreen)).toEqual({ "possession-1:1000": 30 });
  });

  it("sums each defender's options and stacks a strip to 100%", () => {
    const pct = [30, 25, 20, 15, 10];
    expect(partSeries(calls, pct, BALL_PARTS)).toEqual([55, 35, 10]);   // over, under, switch
    expect(partSeries(calls, pct, BIG_PARTS)).toEqual([45, 45, 10]);    // show, drop, switch
    // Two points summing to 99 and 101 still fill the strip: the top series ends at y = 0.
    const polys = stripPolygons([[-2, [50, 49]], [1, [51, 50]]], 300, 100);
    expect(polys).toHaveLength(2);
    expect(polys[0].split(" ")[0]).toBe("0.0,49.5");                    // bottom series' top edge at −2 s
    expect(polys[1].split(" ").slice(0, 2)).toEqual(["0.0,0.0", "300.0,0.0"]);
    expect(stripPolygons([[0, [1, 2]]], 300, 100)).toEqual([]);
  });

  it("calls a favorite only with a clear lead", () => {
    expect(favorite(calls, [30, 25, 20, 15, 10]).clear).toBe(false);   // below 45%
    expect(favorite(calls, [50, 42, 4, 2, 2]).clear).toBe(false);      // lead under 10 points
    const f = favorite(calls, [10, 55, 20, 10, 5]);
    expect(f).toEqual({ top: 1, second: 2, clear: true });
  });
});

// Leakage audit (2026-11-28): the recorded coverage waits for the pick frame everywhere, like the card's Actual column.
describe("recorded coverage waits for the pick frame", () => {
  // Frames 960 to 1060 every 4: index 10 is frame 1000, the first pick frame.
  const timed = (): Play => ({ ...makePlay(), id: "possession-2", frames: Array.from({ length: 26 }, (_, i) => 960 + 4 * i),
                               players: [], ann: { ...makePlay().ann, matchups: [] } } as unknown as Play);

  it("hides a pick's coverage before its pick frame and shows it from then on", () => {
    setMode("full");
    const play = guardRecordedCoverage(timed());
    const first = play.ann!.screens[0];
    live.i0 = 9;                                               // frame 996
    expect(first.covUse).toBeUndefined();
    expect(recordedPending(play, first)).toBe(true);
    expect(coverageText(first)).toBe("");                      // no coverage tag on the court yet
    live.i0 = 10;                                              // frame 1000, the pick frame
    expect(first.covUse).toBe("over");
    expect(recordedPending(play, first)).toBe(false);
    expect(play.ann!.screens[1].covUse).toBeUndefined();       // the re-screen at 1030 is still ahead
    live.i0 = 0;
  });

  it("says TBD on the hover card for a pick ahead of playback", () => {
    setMode("full");
    const play = guardRecordedCoverage(timed());
    live.i0 = 0;
    const s = play.ann!.screens[0];
    const lines = screenLines(play, s, true, recordedPending(play, s));
    expect(lines.filter((l) => l.k.endsWith(" Coverage")).map((l) => l.v)).toEqual(["TBD", "TBD"]);
    live.i0 = 25;
    const after = screenLines(play, s, true, recordedPending(play, s));
    expect(after.filter((l) => l.k.endsWith(" Coverage")).map((l) => l.v)).toEqual(["Over", "Drop"]);
    live.i0 = 0;
  });

  it("is not pending while the coverage is hidden for another reason", () => {
    setMode("predict");
    const play = guardRecordedCoverage(timed());
    expect(recordedPending(play, play.ann!.screens[0])).toBe(false);
  });
});
