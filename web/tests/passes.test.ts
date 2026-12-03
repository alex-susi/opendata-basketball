// Passes on the timeline and their hover card (lib/passes.ts), and the scorebug's themed colours (lib/teamColors.ts).

import { readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import { decodePlay } from "../src/lib/decode";
import { flight, passAt, passCardLines } from "../src/lib/passes";
import { bugColors, contrast } from "../src/lib/teamColors";
import type { PeriodIndex, Play, PlayRow } from "../src/lib/types";

const DATA = join(__dirname, "..", "public", "data");
const json = <T>(name: string): T => JSON.parse(readFileSync(join(DATA, name), "utf8"));
const plays = json<PlayRow[]>("plays.json");
const files = [...new Set(plays.map((r) => r.file))].slice(0, 4);
const loaded: Play[] = [];
for (const file of files) {
  const b = readFileSync(join(DATA, `${file}.bin`));
  const buf = b.buffer.slice(b.byteOffset, b.byteOffset + b.byteLength) as ArrayBuffer;
  const idx = json<PeriodIndex>(`${file}.json`);
  for (const row of plays.filter((r) => r.file === file)) loaded.push(decodePlay(buf, idx.plays[row.id]));
}
const events = loaded.flatMap((play) => play.events.filter((e) => e.kind === "pass").map((e) => ({ play, e })));

describe("passes", () => {
  it("are on the timeline, the offense's only, each with its pass", () => {
    expect(events.length / loaded.length).toBeGreaterThan(1);
    for (const { play, e } of events) {
      const p = passAt(play, e.f);
      expect(p).toBeDefined();
      expect(play.players.find((q) => q.id === p!.pid)?.role).toBe("off");
    }
  });

  it("have a card with the same groups every time and believable flights", () => {
    let measured = 0;
    for (const { play, e } of events) {
      const p = passAt(play, e.f)!;
      const heads = passCardLines(play, p).filter((l) => l.head).map((l) => l.k);
      expect(heads).toEqual(p.lost ? ["Pass", "Before the Pass"] : ["Pass", "Before the Pass", "After the Catch"]);
      const fl = flight(play, p);
      if (fl.dist != null) {
        measured++;
        expect(fl.dist).toBeLessThan(95);
      }
      if (fl.peak != null) expect(fl.peak).toBeLessThan(40);
    }
    expect(measured / events.length).toBeGreaterThan(0.5);
  });
});

describe("scorebug colours", () => {
  it("are pale with dark text by day and deep with white text at night, readable either way", () => {
    for (const fill of ["#D7182A", "#000000", "#FFFFFF", "#F5C518", "#0B3D91", "#7FB2FF"]) {
      const day = bugColors(fill, true), night = bugColors(fill, false);
      expect(contrast(day.fill, day.ink)).toBeGreaterThanOrEqual(6);
      expect(contrast(night.fill, night.ink)).toBeGreaterThanOrEqual(6);
      expect(night.ink).toBe("#FFFFFF");
      expect(contrast(day.fill, "#FFFFFF")).toBeLessThan(contrast(night.fill, "#FFFFFF"));
    }
  });
});
