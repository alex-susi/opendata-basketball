// The trace panel's timeline captions (lib/sequence.ts, layoutTimeline) on real plays: tilted captions lean the way
// their leader runs where they can, and never cross another; screen ticks name the screener.

import { readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import { decodePlay } from "../src/lib/decode";
import { TILT, buildSeq, layoutTimeline, stackIcons, type Tick } from "../src/lib/sequence";
import type { PeriodIndex, Play, PlayRow } from "../src/lib/types";

const DATA = join(__dirname, "..", "public", "data");
const json = <T>(name: string): T => JSON.parse(readFileSync(join(DATA, name), "utf8"));
const plays = json<PlayRow[]>("plays.json");
const loaded: Play[] = [];
for (const file of [...new Set(plays.map((r) => r.file))].slice(0, 8)) {
  const b = readFileSync(join(DATA, `${file}.bin`));
  const buf = b.buffer.slice(b.byteOffset, b.byteOffset + b.byteLength) as ArrayBuffer;
  const idx = json<PeriodIndex>(`${file}.json`);
  for (const row of plays.filter((r) => r.file === file)) loaded.push(decodePlay(buf, idx.plays[row.id]));
}
const WIDTH = 560;
const measure = (text: string) => 6.4 * text.length;
const run = (t: Tick) => Math.min(t.width, 72) * Math.cos((TILT * Math.PI) / 180);
const span = (t: Tick): [number, number] => (t.lean === "left" ? [t.at - run(t), t.at] : [t.at, t.at + run(t)]);

describe("timeline captions", () => {
  const layouts = loaded.map((play) => layoutTimeline(play, buildSeq(play, true), WIDTH, measure));
  const tilted = layouts.flatMap((l) => l.ticks.filter((t) => t.lean !== "flat"));

  it("mostly lean the way their leader runs", () => {
    const leaders = tilted.filter((t) => Math.abs(t.at - t.frac * WIDTH) > 2);
    const along = leaders.filter((t) => (t.at < t.frac * WIDTH ? t.lean === "left" : t.lean === "right"));
    expect(leaders.length).toBeGreaterThan(20);
    expect(along.length / leaders.length).toBeGreaterThan(0.8);
  });

  it("never cross: a right-leaning caption has no left-leaning one starting inside its run", () => {
    for (const l of layouts) {
      const ts = l.ticks.filter((t) => t.lean !== "flat");
      for (const a of ts.filter((t) => t.lean === "right")) {
        for (const b of ts.filter((t) => t.lean === "left" && t.at > a.at)) {
          const [a0, a1] = span(a), [b0, b1] = span(b);
          expect(a0 < b1 + 4 && b0 < a1 + 4, `${a.event.label} / ${b.event.label}`).toBe(false);
        }
      }
    }
  });

  it("credit every screen to its screener", () => {
    let seen = 0;
    for (const play of loaded) {
      for (const s of play.ann!.screens) {
        const ev = play.events.find((e) => e.f === s.f && e.kind === s.kind);
        const scr = play.players.find((p) => p.id === s.scr);
        if (!ev || !scr) continue;
        expect(ev.who, ev.label).toBe(scr.last);
        seen++;
      }
    }
    expect(seen).toBeGreaterThan(50);
  });
});

describe("icon stacks", () => {
  // Ticks at these px along a 400 px timeline; the same frame where `frames` repeats one.
  const ticksAt = (xs: number[], frames = xs.map((_, i) => i * 3)): Tick[] => xs.map((x, i) => ({ k: x, frac: x / 400, event: { f: frames[i], kind: "pass", label: String(i), short: String(i), who: null }, lean: "flat", at: 0, width: 0 }));
  const lay = (xs: number[], frames?: number[]) => stackIcons(ticksAt(xs, frames), 400, 18);

  it("stack only actions at the same frame", () => {
    expect(lay([100, 120, 127, 142]).map((s) => s.ticks.length)).toEqual([1, 1, 1, 1]);
    expect(lay([100, 100, 101], [30, 30, 31]).map((s) => s.ticks.map((t) => t.event.label).join(""))).toEqual(["01", "2"]);
  });

  it("leave an icon with room on its tick, and spread crowded ones the least, in order, without overlap", () => {
    const apart = lay([100, 118, 136]);
    expect(apart.map((s) => s.x)).toEqual([100, 118, 136]);
    expect(apart.every((s) => !s.lifted)).toBe(true);
    const crowd = lay([100, 105, 110]);
    expect(crowd.map((s) => s.x)).toEqual([87, 105, 123]);
    expect(crowd.map((s) => s.lifted)).toEqual([true, false, true]);
    for (const xs of [[50, 52, 60, 66, 75, 90], [2, 3, 4, 395, 398, 399], [10, 30, 31, 45, 47, 49, 70]]) {
      const out = lay(xs);
      for (let i = 1; i < out.length; i++) expect(out[i].x - out[i - 1].x).toBeGreaterThanOrEqual(18 - 1e-9);
      expect(out[0].x).toBeGreaterThanOrEqual(9);
      expect(out[out.length - 1].x).toBeLessThanOrEqual(391);
    }
  });
});
