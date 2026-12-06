// The live screen-coverage model ported to the browser (lib/coverageModel.ts) against the forecasts the R pipeline
// saved (screen_coverage/01_scripts/04_site/09_export_move_players.R). With no player moved the port must give the
// live model's forecast back at every eligible frame. Three screens per game by default; COVERAGE_MODEL_FULL=1 checks
// every screen (several minutes).

import { readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import { decodeCoverageModel, eligibleAt, forecastAt, savedAt, screenInputs, type CoverageModelFile } from "../src/lib/coverageModel";

const DATA = join(__dirname, "..", "public", "data");
const GAMES = [114086, 114099, 114169, 114234, 114243, 178442, 179612, 184439, 188630, 191313];
const FULL = process.env.COVERAGE_MODEL_FULL === "1";
const load = (g: number) => decodeCoverageModel(JSON.parse(readFileSync(join(DATA, `coverage_model_${g}.json`), "utf8")) as CoverageModelFile);

describe("coverage model port", () => {
  for (const g of GAMES) {
    it(`gives back the saved forecasts in game ${g}`, () => {
      const m = load(g);
      const list = [...m.screens.values()];
      const pick = FULL ? list : [list[0], list[Math.floor(list.length / 2)], list[list.length - 1]];
      let worst = 0, rows = 0;
      for (const s of pick) {
        const inp = screenInputs(m, s, null);
        for (let off = m.file.offsets[0]; off <= m.file.offsets[1]; off++) {
          if (!eligibleAt(s, m, off)) continue;
          const got = forecastAt(inp, off)!, want = savedAt(s, m, off)!;
          expect(Math.abs(got.reduce((a, b) => a + b, 0) - 1)).toBeLessThan(1e-9);
          for (let j = 0; j < 5; j++) worst = Math.max(worst, Math.abs(got[j] - want[j]));
          rows++;
        }
      }
      console.log(`game ${g}: ${pick.length} screens, ${rows} frames, largest difference ${worst.toExponential(2)}`);
      expect(rows).toBeGreaterThan(0);
      expect(worst).toBeLessThan(1e-4);
    }, 600_000);
  }

  it("changes the forecast when a screen player is moved, and only then", () => {
    const m = load(GAMES[0]);
    const s = [...m.screens.values()].find((q) => eligibleAt(q, m, 0))!;
    const still = forecastAt(screenInputs(m, s, new Map([[s.roster[3], [0, 0]]])), 0)!;
    expect(still).toEqual(forecastAt(screenInputs(m, s, null), 0));
    // The screener's defender 8 ft deeper toward the hoop.
    const moved = forecastAt(screenInputs(m, s, new Map([[s.roster[3], [8, 0]]])), 0)!;
    expect(Math.max(...moved.map((u, j) => Math.abs(u - still[j])))).toBeGreaterThan(1e-3);
    expect(Math.abs(moved.reduce((a, b) => a + b, 0) - 1)).toBeLessThan(1e-9);
  });
});
