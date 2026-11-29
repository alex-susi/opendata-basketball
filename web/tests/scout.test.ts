// The Scout tab's filters, tendencies and address (lib/scout.ts, coverage product plan Phase 7), and the published
// screen table's agreement with the coverage file.
import { existsSync, readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import { emptyScout, filterScout, notRead, parseScout, probAt, scoutQuery, SCOUT_SCHEMA, tendencies, wilson,
         type ScoutFile, type ScoutScreen } from "../src/lib/scout";

const CALLS = ["over + show", "over + drop", "under + drop", "under + show", "switch"];
const screen = (id: string, extra: Partial<ScoutScreen>): ScoutScreen => ({
  id, poss: `poss-${id}`, game: 1, period: 1, f0: 100, gc: 500, sc: 14, def: 10, off: 20, transition: false,
  loc: "middle", region: "middle three", handoff: false, q: 5, h: 1, s: 2, bd: 3, sd: 4,
  names: ["H", "S", "BD", "SD"], groups: ["guard", "big", "guard", "big"],
  status: [0, 0, 0, 0, 0, 0], forecast: Array(6).fill([200, 500, 100, 100, 100]), avail: 1, stop: null, recorded: "over + drop",
  ...extra,
});
const file: ScoutFile = {
  schema_version: 1, model: "", release: "", calls: CALLS, horizons: [-2, -1, -0.4, 0, 0.4, 1],
  status_codes: ["eligible", "short_history", "players_missing", "other_possession", "after_stop"], groups: ["guard", "wing", "big"],
  held_out: "", generated: "", teams: [{ id: 10, name: "A" }, { id: 11, name: "B" }],
  games: [{ id: 2, date: "2026-01-01", home: 10, away: 11, home_score: 1, away_score: 2 }, { id: 1, date: "2025-01-01", home: 10, away: 11, home_score: 1, away_score: 2 }],
  outside: [{ game: 1, def: 10, scope: "outside", call: "ice", N: 3 }, { game: 1, def: 11, scope: "outside", call: "blitz", N: 2 },
            { game: 2, def: 10, scope: "left_out", call: "switch", N: 1 }],
  screens: [
    screen("a", { f0: 300 }),
    // Switch is favored only after the pick marker: early moments must not see it.
    screen("b", { game: 2, def: 11, recorded: "switch", groups: ["guard", "guard", "wing", "guard"],
                  forecast: [[200, 200, 200, 200, 200], [200, 200, 200, 200, 200], [200, 200, 200, 200, 200], [100, 100, 100, 100, 600], [0, 0, 0, 0, 1000], [0, 0, 0, 0, 1000]] }),
    screen("c", { f0: 50, loc: "wing", period: 5, transition: true, status: [1, 0, 0, 4, 4, 4], forecast: [null, [200, 500, 100, 100, 100], [200, 500, 100, 100, 100], null, null, null] }),
  ],
};

describe("filters", () => {
  it("keeps every screen with no filter, in game order then time order", () => {
    expect(filterScout(file, emptyScout()).map((s) => s.id)).toEqual(["b", "c", "a"]);
  });

  it("judges the probability filter at the chosen moment only", () => {
    const q = { ...emptyScout(), probOf: "switch", probMin: 50 };
    q.horizon = 2;
    expect(filterScout(file, q).map((s) => s.id)).toEqual([]);       // −0.4 s: nobody favors switch yet
    q.horizon = 3;
    expect(filterScout(file, q).map((s) => s.id)).toEqual(["b"]);    // the pick marker
    q.probMin = 70;
    expect(filterScout(file, q)).toHaveLength(0);
  });

  it("sums a defender's part over the coverages that hold it, and drops screens without a forecast", () => {
    expect(probAt(file, file.screens[0], 3, "over")).toBeCloseTo(70);
    expect(probAt(file, file.screens[0], 3, "drop")).toBeCloseTo(60);
    expect(probAt(file, file.screens[2], 3, "over")).toBeNull();
    expect(filterScout(file, { ...emptyScout(), probOf: "over", probMin: 0 }).map((s) => s.id)).toEqual(["b", "a"]);
  });

  it("filters by defense, groups, location, quarter, chance type and recorded coverage", () => {
    expect(filterScout(file, { ...emptyScout(), def: ["11"] }).map((s) => s.id)).toEqual(["b"]);
    expect(filterScout(file, { ...emptyScout(), sdGroup: ["big"] }).map((s) => s.id)).toEqual(["c", "a"]);
    expect(filterScout(file, { ...emptyScout(), loc: ["wing"] }).map((s) => s.id)).toEqual(["c"]);
    expect(filterScout(file, { ...emptyScout(), quarter: ["OT"] }).map((s) => s.id)).toEqual(["c"]);
    expect(filterScout(file, { ...emptyScout(), transition: "half" }).map((s) => s.id)).toEqual(["b", "a"]);
    expect(filterScout(file, { ...emptyScout(), recorded: ["switch"] }).map((s) => s.id)).toEqual(["b"]);
  });

  it("ignores the recorded filter while the recorded coverage is hidden", () => {
    expect(filterScout(file, { ...emptyScout(), recorded: ["switch"], reveal: false })).toHaveLength(3);
  });
});

describe("tendencies", () => {
  it("counts screens, gives the recorded share an interval and averages the forecast where it exists", () => {
    const t = tendencies(file, file.screens, 3, true);
    expect([t.screens, t.games, t.forecasted]).toEqual([3, 2, 2]);
    const drop = t.rows.find((r) => r.call === "over + drop")!;
    expect(drop.n).toBe(2);
    expect(drop.share).toBeCloseTo(2 / 3);
    expect(drop.lo!).toBeLessThan(2 / 3);
    expect(drop.hi!).toBeGreaterThan(2 / 3);
    expect(drop.avg).toBeCloseTo((0.5 + 0.1) / 2);
    expect(t.rows.reduce((s, r) => s + (r.avg ?? 0), 0)).toBeCloseTo(1);
  });

  it("reads nothing recorded while hidden", () => {
    const t = tendencies(file, file.screens, 3, false);
    expect(t.rows.every((r) => r.n == null && r.share == null && r.lo == null)).toBe(true);
    expect(t.rows[1].avg).toBeCloseTo(0.3);
  });

  it("has a Wilson interval that widens for small samples", () => {
    const [a, b] = wilson(5, 15), [c, d] = wilson(50, 150);
    expect(b - a).toBeGreaterThan(d - c);
    expect(wilson(0, 0)).toEqual([0, 1]);
  });

  it("counts the screens the model does not read for the chosen defenses", () => {
    expect(notRead(file, emptyScout())).toEqual({ outside: { ice: 3, blitz: 2 }, leftOut: 1 });
    expect(notRead(file, { ...emptyScout(), def: ["11"] })).toEqual({ outside: { blitz: 2 }, leftOut: 0 });
  });
});

describe("address", () => {
  it("round-trips the filters and the selected screen", () => {
    const q = { ...emptyScout(), def: ["10", "11"], sdGroup: ["big"], horizon: 1, probOf: "switch", probMin: 35, reveal: false, transition: "transition" as const };
    const back = parseScout(scoutQuery(q, "pick-1"), 6);
    expect(back.filters).toEqual(q);
    expect(back.sel).toBe("pick-1");
    expect(scoutQuery(emptyScout(), null)).toBe("");
  });

  it("falls back to the defaults on a bad address", () => {
    const back = parseScout("horizon=9&probOf=switch&probMin=400&transition=x", 6);
    expect(back.filters.horizon).toBe(3);
    expect(back.filters.probMin).toBe(100);
    expect(back.filters.transition).toBe("");
  });
});

// The exported table, when present: the coverage file's screens, players, recorded coverages and forecasts.
const dir = new URL("../public/data/", import.meta.url);
const have = existsSync(new URL("coverage_scout.json", dir)) && existsSync(new URL("coverage_frames.json", dir));
describe.skipIf(!have)("coverage_scout.json", () => {
  it("agrees with coverage_frames.json screen by screen", () => {
    const sc = JSON.parse(readFileSync(new URL("coverage_scout.json", dir), "utf8")) as ScoutFile;
    const cov = JSON.parse(readFileSync(new URL("coverage_frames.json", dir), "utf8"));
    expect(sc.schema_version).toBe(SCOUT_SCHEMA);
    expect(sc.calls).toEqual(cov.calls);
    const byId = new Map<string, { poss: string; s: any }>();
    for (const [poss, list] of Object.entries(cov.possessions as Record<string, any[]>)) for (const s of list) byId.set(s.id, { poss, s });
    expect(sc.screens).toHaveLength(byId.size);
    const lo = cov.offsets[0];
    for (const s of sc.screens) {
      const c = byId.get(s.id)!;
      expect(c.poss).toBe(s.poss);
      expect([s.f0, s.h, s.s, s.bd, s.sd, s.recorded]).toEqual([c.s.f0, c.s.h, c.s.s, c.s.bd, c.s.sd, c.s.recorded.call]);
      sc.horizons.forEach((t, i) => {
        const o = Math.round(t * 25) - lo;
        expect(s.status[i]).toBe(c.s.forecast.status[o]);
        const p = s.forecast[i];
        if (p) p.forEach((v, j) => expect(Math.abs(v / 10 - c.s.forecast.p[j][o])).toBeLessThanOrEqual(0.5 + 1e-9));
        else expect(c.s.forecast.p[0][o]).toBeNull();
      });
    }
  });
});
