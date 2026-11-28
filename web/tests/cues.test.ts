// The Observed Cues lookup (lib/cues.ts, coverage product plan Phase 7) and the published file's contract: the
// measurements only, aligned with the coverage file's screens and window.
import { existsSync, readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import { cuesAt, CUES_SCHEMA, type CuesFile, type CueSeries } from "../src/lib/cues";

const series = (n: number, v: (i: number) => number | null): (number | null)[] => Array.from({ length: n }, (_, i) => v(i));
const def = (n: number, k: number): CueSeries => ({
  lvl: series(n, (i) => (i === 0 ? null : -k * 10 - i)), h_d: series(n, (i) => 100 + i), h_c: series(n, (i) => (i % 2 ? 25 : -12)),
  s_d: series(n, (i) => 50 + i), s_c: series(n, () => null),
});
const file: CuesFile = {
  schema_version: 1, cues: "test", fps: 25, offsets: [-50, 38], generated: "",
  possessions: { "possession-1": [{ id: "pick-1", f0: 1000, h: 1, s: 2, bd_id: 3, sd_id: 4, bd: def(89, 1), sd: def(89, 3) }] },
};

describe("cuesAt", () => {
  it("reads a frame in feet and feet per second, keeping nulls", () => {
    const r = cuesAt(file, "possession-1", 960, 1000)!;          // offset −40, index 10
    expect(r.t).toBeCloseTo(-1.6);
    expect(r.bd.depth).toBeCloseTo(-2.0);
    expect(r.sd.depth).toBeCloseTo(-4.0);
    expect(r.bd.toHandler).toBeCloseTo(11.0);
    expect(r.bd.onHandler).toBeCloseTo(-1.2);
    expect(r.bd.toScreener).toBeCloseTo(6.0);
    expect(r.bd.onScreener).toBeNull();
    expect(cuesAt(file, "possession-1", 950, 1000)!.bd.depth).toBeNull();   // first frame of the window
  });

  it("answers null outside the window or for another screen", () => {
    expect(cuesAt(file, "possession-1", 949, 1000)).toBeNull();
    expect(cuesAt(file, "possession-1", 1039, 1000)).toBeNull();
    expect(cuesAt(file, "possession-1", 1038, 1000)).not.toBeNull();
    expect(cuesAt(file, "possession-1", 1000, 1001)).toBeNull();
    expect(cuesAt(file, "possession-2", 1000, 1000)).toBeNull();
    expect(cuesAt(file, "possession-1", 1000, null)).toBeNull();
  });
});

// The exported file, when present: same screens as the coverage file, and no forecast or recorded coverage in it.
const dir = new URL("../public/data/", import.meta.url);
const have = existsSync(new URL("coverage_cues.json", dir)) && existsSync(new URL("coverage_frames.json", dir));
describe.skipIf(!have)("coverage_cues.json", () => {
  it("matches the coverage file's screens and window and holds measurements only", () => {
    const cues = JSON.parse(readFileSync(new URL("coverage_cues.json", dir), "utf8")) as CuesFile;
    const cov = JSON.parse(readFileSync(new URL("coverage_frames.json", dir), "utf8"));
    expect(cues.schema_version).toBe(CUES_SCHEMA);
    expect(cues.offsets).toEqual(cov.offsets);
    const n = cues.offsets[1] - cues.offsets[0] + 1;
    const keys = (f: { possessions: Record<string, { f0: number }[]> }) =>
      Object.entries(f.possessions).flatMap(([p, l]) => l.map((s) => `${p}:${s.f0}`)).sort();
    expect(keys(cues)).toEqual(keys(cov));
    for (const list of Object.values(cues.possessions)) {
      for (const s of list) {
        expect(Object.keys(s).sort()).toEqual(["bd", "bd_id", "f0", "h", "id", "s", "sd", "sd_id"]);
        for (const d of [s.bd, s.sd]) {
          expect(Object.keys(d).sort()).toEqual(["h_c", "h_d", "lvl", "s_c", "s_d"]);
          for (const v of Object.values(d)) expect(v).toHaveLength(n);
        }
      }
    }
    // The four players match the coverage file's.
    const scr = Object.values(cov.possessions as Record<string, { id: string; h: number; s: number; bd: number; sd: number }[]>).flat();
    const byId = new Map(Object.values(cues.possessions).flat().map((s) => [s.id, s]));
    for (const s of scr) {
      const c = byId.get(s.id)!;
      expect([c.h, c.s, c.bd_id, c.sd_id]).toEqual([s.h, s.s, s.bd, s.sd]);
    }
  });
});
