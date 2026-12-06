// The Scout tab's screens, filters and tendencies (Screen Coverage > Scout, coverage product plan Phase 7, 2026-11-28).
//
// coverage_scout.json is written by screen_coverage/01_scripts/04_site/03_export_scout.R: one row per five-coverage screen of
// the ten games with its context, its four players (names and guard / wing / big groups), the live model's held-out
// forecast at six fixed moments around the pick frame (tenths of a percent, null where the moment has none) and the
// recorded coverage in its own field. Everything here counts screens, never frames.
//
// The plan's rules this file keeps:
//   - the forecast moment is chosen before any probability filter, and a screen is judged on that moment's own
//     forecast only (never its best value over the play)
//   - the recorded share and the average forecast are separate numbers, each with its own screen count, and the
//     recorded share carries a 95% interval so a handful of screens never reads as a settled tendency
//   - the recorded coverage can be hidden: then no filter, column or share reads it

export const SCOUT_SCHEMA = 1;

export interface ScoutScreen {
  id: string; poss: string; game: number; period: number; f0: number;
  /** Game clock and shot clock at the pick frame (s); the shot clock can be null. */
  gc: number; sc: number | null;
  def: number; off: number; transition: boolean;
  /** picks.locationType (middle, wing, stepUp) and picks.region. */
  loc: string; region: string; handoff: boolean;
  /** The chance's tracking quality index (0-5). */
  q: number | null;
  /** Ball handler, screener, the handler's defender, the screener's defender. */
  h: number; s: number; bd: number; sd: number;
  /** Names and groups in that order. */
  names: string[]; groups: string[];
  /** Each horizon's status (index into status_codes) and forecast (tenths of a percent per coverage, or null). */
  status: number[]; forecast: (number[] | null)[];
  /** Share of frames with a forecast from −2 s to the stop. */
  avail: number;
  stop: { t: number; kind: string } | null;
  recorded: string;
}
export interface ScoutFile {
  schema_version: number; model: string; release: string; calls: string[]; horizons: number[]; status_codes: string[];
  groups: string[]; held_out: string; generated: string;
  teams: { id: number; name: string }[];
  games: { id: number; date: string; home: number; away: number; home_score: number; away_score: number }[];
  /** Screens the model does not read: outside the five coverages, or five-coverage screens left out for tracking. */
  outside: { game: number; def: number; scope: "outside" | "left_out"; call: string; N: number }[];
  screens: ScoutScreen[];
}

const base = `${import.meta.env.BASE_URL}data/`;
let file: Promise<ScoutFile | null> | null = null;
/** Fetched once; null when the file has not been exported or has another schema. */
export function loadScout(): Promise<ScoutFile | null> {
  file ??= fetch(`${base}coverage_scout.json`, { cache: "no-cache" })
    .then((r) => (r.ok ? (r.json() as Promise<ScoutFile>) : null))
    .then((f) => {
      if (f && f.schema_version !== SCOUT_SCHEMA) {
        console.error(`coverage_scout.json has schema ${f.schema_version}, the Scout tab reads ${SCOUT_SCHEMA}: rerun screen_coverage/01_scripts/04_site/03_export_scout.R`);
        return null;
      }
      return f;
    })
    .catch(() => null);
  return file;
}

// ---- filters ---------------------------------------------------------------------------------------------------

/** The probability filter's targets: a full coverage, or one defender's part (summed over the coverages with it). */
export const PARTS = ["over", "under", "show", "drop"] as const;

export interface ScoutFilters {
  def: string[]; game: string[];
  handler: string[]; screener: string[]; bdef: string[]; sdef: string[];
  bdGroup: string[]; sdGroup: string[]; sGroup: string[];
  loc: string[]; quarter: string[]; transition: "" | "half" | "transition";
  /** Index into the file's horizons. */
  horizon: number;
  /** A coverage or part, and the least probability (whole percent) it must have at the horizon. */
  probOf: string; probMin: number;
  recorded: string[];
  /** Whether the recorded coverage may be seen (column, filter and share). */
  reveal: boolean;
}
export const DEFAULT_HORIZON = 3;   // the pick marker
export const emptyScout = (): ScoutFilters => ({
  def: [], game: [], handler: [], screener: [], bdef: [], sdef: [], bdGroup: [], sdGroup: [], sGroup: [],
  loc: [], quarter: [], transition: "", horizon: DEFAULT_HORIZON, probOf: "", probMin: 0, recorded: [], reveal: true,
});

/** A screen's forecast at a horizon for a coverage or a part, in percent; null when the moment has no forecast. */
export function probAt(f: ScoutFile, s: ScoutScreen, horizon: number, of: string): number | null {
  const p = s.forecast[horizon];
  if (!p) return null;
  const j = f.calls.indexOf(of);
  if (j >= 0) return p[j] / 10;
  return f.calls.reduce((sum, c, k) => sum + (c.split(" + ").includes(of) ? p[k] : 0), 0) / 10;
}

const has = (list: string[], v: string | number) => !list.length || list.includes(String(v));
const quarterOf = (period: number) => (period >= 5 ? "OT" : String(period));

/** The screens that pass every filter, in game order then time order. */
export function filterScout(f: ScoutFile, q: ScoutFilters): ScoutScreen[] {
  const order = new Map(f.games.map((g, i) => [g.id, i]));
  return f.screens.filter((s) =>
    has(q.def, s.def) && has(q.game, s.game) &&
    has(q.handler, s.h) && has(q.screener, s.s) && has(q.bdef, s.bd) && has(q.sdef, s.sd) &&
    has(q.bdGroup, s.groups[2]) && has(q.sdGroup, s.groups[3]) && has(q.sGroup, s.groups[1]) &&
    has(q.loc, s.loc) && has(q.quarter, quarterOf(s.period)) &&
    (q.transition === "" || (q.transition === "transition") === s.transition) &&
    (!q.probOf || (probAt(f, s, q.horizon, q.probOf) ?? -1) >= q.probMin) &&
    (!q.reveal || has(q.recorded, s.recorded)),
  ).sort((a, b) => (order.get(a.game) ?? 0) - (order.get(b.game) ?? 0) || a.f0 - b.f0);
}

// ---- tendencies -------------------------------------------------------------------------------------------------

/** Wilson 95% interval for k of n. */
export function wilson(k: number, n: number): [number, number] {
  if (!n) return [0, 1];
  const z = 1.96, p = k / n, d = 1 + (z * z) / n;
  const mid = (p + (z * z) / (2 * n)) / d;
  const half = (z * Math.sqrt((p * (1 - p)) / n + (z * z) / (4 * n * n))) / d;
  return [Math.max(0, mid - half), Math.min(1, mid + half)];
}

export interface Tendency {
  call: string;
  /** Recorded: screens with this coverage, their share and its 95% interval (null while hidden). */
  n: number | null; share: number | null; lo: number | null; hi: number | null;
  /** Forecast: the average probability at the horizon over the screens that have one. */
  avg: number | null;
}
export interface Tendencies { rows: Tendency[]; screens: number; games: number; forecasted: number }

/** Recorded share against the average forecast at the horizon, per coverage, over a set of screens. */
export function tendencies(f: ScoutFile, list: ScoutScreen[], horizon: number, reveal: boolean): Tendencies {
  const withF = list.filter((s) => s.forecast[horizon]);
  const rows = f.calls.map((call, j) => {
    const k = list.filter((s) => s.recorded === call).length;
    const [lo, hi] = wilson(k, list.length);
    const avg = withF.length ? withF.reduce((sum, s) => sum + s.forecast[horizon]![j], 0) / withF.length / 1000 : null;
    return reveal && list.length ? { call, n: k, share: k / list.length, lo, hi, avg } : { call, n: null, share: null, lo: null, hi: null, avg };
  });
  return { rows, screens: list.length, games: new Set(list.map((s) => s.game)).size, forecasted: withF.length };
}

/** Screens the model does not read for the chosen defenses and games: counts by coverage. */
export function notRead(f: ScoutFile, q: ScoutFilters): { outside: Record<string, number>; leftOut: number } {
  const outside: Record<string, number> = {};
  let leftOut = 0;
  for (const r of f.outside) {
    if (!has(q.def, r.def) || !has(q.game, r.game)) continue;
    if (r.scope === "left_out") leftOut += r.N;
    else outside[r.call] = (outside[r.call] ?? 0) + r.N;
  }
  return { outside, leftOut };
}

// ---- the address ------------------------------------------------------------------------------------------------
// The filters and the selected screen live in the address after #/coverage-scout?, so a link reopens the same view.

const LISTS = ["def", "game", "handler", "screener", "bdef", "sdef", "bdGroup", "sdGroup", "sGroup", "loc", "quarter", "recorded"] as const;

export function scoutQuery(q: ScoutFilters, sel: string | null): string {
  const p = new URLSearchParams();
  for (const k of LISTS) if (q[k].length) p.set(k, q[k].join("|"));
  if (q.transition) p.set("transition", q.transition);
  if (q.horizon !== DEFAULT_HORIZON) p.set("horizon", String(q.horizon));
  if (q.probOf) { p.set("probOf", q.probOf); p.set("probMin", String(q.probMin)); }
  if (!q.reveal) p.set("reveal", "0");
  if (sel) p.set("sel", sel);
  return p.toString();
}

export function parseScout(query: string, horizons: number): { filters: ScoutFilters; sel: string | null } {
  const p = new URLSearchParams(query);
  const q = emptyScout();
  for (const k of LISTS) { const v = p.get(k); if (v) q[k] = v.split("|").filter(Boolean); }
  const tr = p.get("transition");
  if (tr === "half" || tr === "transition") q.transition = tr;
  const hz = Number(p.get("horizon"));
  if (p.has("horizon") && Number.isInteger(hz) && hz >= 0 && hz < horizons) q.horizon = hz;
  const of = p.get("probOf");
  if (of) { q.probOf = of; q.probMin = Math.min(100, Math.max(0, Number(p.get("probMin")) || 0)); }
  q.reveal = p.get("reveal") !== "0";
  return { filters: q, sel: p.get("sel") };
}
