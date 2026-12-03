// Paint touches (lib/paint.ts) and the screener's roll, pop or slip after a pick (web/scripts/cuts.R, lib/cuts.ts).

import { readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import { decodePlay } from "../src/lib/decode";
import { cutLines, frameIndex } from "../src/lib/context";
import { pickOfRun, SCREENER_RUNS } from "../src/lib/cuts";
import { guardRecordedCoverage } from "../src/lib/coverageView.svelte";
import { paintCardLines, paintTouches } from "../src/lib/paint";
import { courtRegion } from "../src/lib/regions";
import type { PeriodIndex, Play, PlayRow } from "../src/lib/types";

const DATA = join(__dirname, "..", "public", "data");
const json = <T>(name: string): T => JSON.parse(readFileSync(join(DATA, name), "utf8"));
const plays = json<PlayRow[]>("plays.json");
const files = [...new Set(plays.map((r) => r.file))].slice(0, 6);
const loaded: Play[] = [];
for (const file of files) {
  const b = readFileSync(join(DATA, `${file}.bin`));
  const buf = b.buffer.slice(b.byteOffset, b.byteOffset + b.byteLength) as ArrayBuffer;
  const idx = json<PeriodIndex>(`${file}.json`);
  for (const row of plays.filter((r) => r.file === file)) loaded.push(decodePlay(buf, idx.plays[row.id]));
}

describe("paint touches", () => {
  const all = loaded.flatMap((play) => paintTouches(play).map((pt) => ({ play, pt })));

  it("are the offense's, in the paint at their frame, one per touch, each on the timeline", () => {
    expect(all.length / loaded.length).toBeGreaterThan(0.5);
    for (const { play, pt } of all) {
      const me = play.players.find((q) => q.id === pt.pid)!;
      expect(me.role).toBe("off");
      const i = frameIndex(play, pt.f);
      expect(["key", "ra"]).toContain(courtRegion(me.x[i], me.y[i]));
      expect(pt.f).toBeGreaterThanOrEqual(pt.t.f0);
      expect(pt.f).toBeLessThanOrEqual(pt.t.f1);
      expect(play.events.some((e) => e.kind === "paint" && e.f === pt.f)).toBe(true);
    }
    for (const play of loaded) {
      const touches = paintTouches(play).map((pt) => pt.t);
      expect(new Set(touches).size).toBe(touches.length);
    }
  });

  it("have a card with the same rows every time", () => {
    const keys = paintCardLines(all[0].play, all[0].pt).map((l) => l.k);
    for (const { play, pt } of all) expect(paintCardLines(play, pt).map((l) => l.k)).toEqual(keys);
  });
});

describe("rolls, pops and slips", () => {
  const runs = loaded.flatMap((play) => (play.ann?.cuts ?? []).filter((c) => SCREENER_RUNS.has(c.kind)).map((c) => ({ play, c })));

  it("are found, each the screener of a pick at its start", () => {
    for (const kind of ["roll", "pop", "slip"]) expect(runs.some(({ c }) => c.kind === kind)).toBe(true);
    for (const { play, c } of runs) {
      expect(play.ann!.screens.some((s) => s.kind === "pick" && s.scr === c.pid && s.f >= c.f && s.f <= c.f1)).toBe(true);
      expect(c.crash).toBeUndefined();
    }
  });

  it("are never also a basket cut or another run by the same screener (no double counting)", () => {
    for (const { play, c } of runs) {
      const twins = (play.ann!.cuts ?? []).filter((o) => o !== c && o.pid === c.pid && (o.kind === "basket" || SCREENER_RUNS.has(o.kind))
        && o.f <= c.f1 && o.f1 >= c.f);
      expect(twins).toEqual([]);
    }
  });

  it("have the same card rows as every other cut", () => {
    const plain = loaded.flatMap((play) => (play.ann?.cuts ?? []).filter((c) => !SCREENER_RUNS.has(c.kind) && c.crash == null).map((c) => ({ play, c })));
    const keys = cutLines(plain[0].play, plain[0].c).map((l) => l.k);
    for (const { play, c } of [...plain, ...runs]) expect(cutLines(play, c).map((l) => l.k)).toEqual(keys);
  });
});

describe("a roll's, pop's or slip's coverage", () => {
  it("is hidden and shown with its pick's (no leak ahead of the pick frame)", () => {
    let checked = 0;
    for (const play of loaded.slice(0, 80)) {
      guardRecordedCoverage(play);
      for (const c of play.ann?.cuts ?? []) {
        const s = pickOfRun(play, c);
        if (!s) continue;
        expect(c.cov).toBe(s.covScr);
        checked++;
      }
    }
    expect(checked).toBeGreaterThan(0);
  });
});
