// The Move Players switch on the Screen Coverage Prediction card (owner, 2026-12-06).
//
// With the switch on, the four players of the screen the card follows (ball handler, screener and their two
// defenders) can be dragged on the court (Stage.svelte), and the card shows the live model's prediction for the moved
// players, run in the browser (lib/coverageModel.ts), with each option's change from the real prediction.
//   - A moved player keeps his offset at every frame, so playing or scrubbing on shows his own movement from the new
//     spot. The other players and the ball keep their tracked positions.
//   - Moves belong to one screen ("<possession>:<pick frame>"); the court shows them while the card follows that
//     screen. Reset puts that screen's players back; turning the switch off puts every player back.
//   - The prediction at the current frame is computed at once; the rest of the screen's trace is filled in small
//     chunks after it, so dragging stays smooth.

import { cuesFromInputs, forecastAt, loadCoverageModel, screenInputs, type CoverageModel, type ModelScreen, type Moves, type ScreenInputs } from "./coverageModel";
import type { DefenderCues } from "./cues";
import { forecastVisible, screenKey, selectedScreen } from "./coverageView.svelte";
import type { Play } from "./types";

export const moveView = $state({
  on: false,
  /** Feet added to each moved player's position (play's stored frame: x toward the attacked hoop), by screen. */
  moves: {} as Record<string, Record<number, [number, number]>>,
  /** The player being dragged right now. */
  dragging: null as number | null,
});

/** The game id in a possession id ("possession-114243-1-0"). */
export const gameOfPossession = (poss: string): number | null => {
  const m = /^possession-(\d+)-/.exec(poss);
  return m ? Number(m[1]) : null;
};

// Models by game: undefined until asked for, then null while loading or when the file is missing.
let models = $state.raw<Record<number, CoverageModel | null>>({});
const asked = new Set<number>();

/** The game's model once loaded (the first call starts the download, about 3 MB). */
export function modelOf(game: number | null): CoverageModel | null {
  if (game == null) return null;
  if (!asked.has(game)) {
    asked.add(game);
    loadCoverageModel(game).then((m) => { models = { ...models, [game]: m }; });
  }
  return models[game] ?? null;
}

export interface MoveTarget {
  key: string;
  model: CoverageModel;
  screen: ModelScreen;
  /** The four screen players: ball handler, screener and their two defenders. */
  movable: Set<number>;
}

/** The screen whose players can be dragged at a frame: the one the card follows, when the switch is on, its game's
 * model has loaded and the live model forecasts that screen. Null otherwise. */
export function moveTarget(play: Play | null, frame: number): MoveTarget | null {
  if (!moveView.on || !play) return null;
  const sel = selectedScreen(play, frame);
  if (!sel || !forecastVisible(play.id, sel.pick.f)) return null;
  const model = modelOf(gameOfPossession(play.id));
  const screen = model ? screenByPick(model, sel.pick.f) : null;
  if (!model || !screen || screen.roster[0] !== sel.pick.use || screen.roster[1] !== sel.pick.scr) return null;
  return { key: screenKey(play.id, sel.pick.f), model, screen, movable: new Set(screen.roster.slice(0, 4)) };
}

const byPick = new WeakMap<CoverageModel, Map<number, ModelScreen>>();
function screenByPick(m: CoverageModel, f0: number): ModelScreen | null {
  let map = byPick.get(m);
  if (!map) {
    map = new Map([...m.screens.values()].map((s) => [s.f0, s]));
    byPick.set(m, map);
  }
  return map.get(f0) ?? null;
}

export const movesOf = (key: string | null): Moves | null => {
  const m = key ? moveView.moves[key] : undefined;
  if (!m) return null;
  const out: Moves = new Map();
  for (const [pid, d] of Object.entries(m)) if (d[0] !== 0 || d[1] !== 0) out.set(Number(pid), [d[0], d[1]]);
  return out.size ? out : null;
};

export function setMove(key: string, pid: number, dx: number, dy: number): void {
  moveView.moves[key] = { ...(moveView.moves[key] ?? {}), [pid]: [dx, dy] };
}

export function resetMoves(key: string | null): void {
  if (key) delete moveView.moves[key];
}

export function setMoveSwitch(on: boolean): void {
  moveView.on = on;
  if (!on) {
    moveView.moves = {};
    moveView.dragging = null;
  }
}

// ---- the moved prediction ---------------------------------------------------------------------------------------

/** The moved prediction of one screen: five probabilities per offset from the window's start (null where the live
 * model has none, or not computed yet). */
export interface MovedForecast { key: string; sig: string; p: (number[] | null)[]; done: boolean }

let moved = $state.raw<Record<string, MovedForecast>>({});
let job: { key: string; sig: string; timer: ReturnType<typeof setTimeout> | null } | null = null;
const CHUNK = 6;   // offsets per step of the background fill (each about 6 ms)

const signature = (moves: Moves | null) => (moves ? [...moves].sort((a, b) => a[0] - b[0]).map(([p, d]) => `${p}:${d[0].toFixed(3)},${d[1].toFixed(3)}`).join(" ") : "");

/** The moved prediction of a screen, as far as it has been computed (null when nothing is moved). */
export function movedForecast(key: string | null, moves: Moves | null): MovedForecast | null {
  if (!key || !moves) return null;
  const r = moved[key];
  return r && r.sig === signature(moves) ? r : null;
}

/** Bring a screen's moved prediction up to date: the current offset at once, the rest in the background. */
export function updateMoved(m: CoverageModel, s: ModelScreen, key: string, moves: Moves | null, offNow: number): void {
  if (!moves) {
    if (job?.key === key && job.timer) clearTimeout(job.timer);
    if (moved[key]) {
      const { [key]: _gone, ...rest } = moved;
      moved = rest;
    }
    return;
  }
  const sig = signature(moves), [lo, hi] = m.file.offsets;
  const have = moved[key];
  const inp: ScreenInputs = cachedInputs(m, s, key, sig, moves);
  let p = have && have.sig === sig ? have.p.slice() : new Array<number[] | null>(hi - lo + 1).fill(null);
  const k = offNow - lo;
  if (k >= 0 && k < p.length && p[k] == null) {
    p[k] = forecastAt(inp, offNow);
    moved = { ...moved, [key]: { key, sig, p, done: have?.sig === sig ? have.done : false } };
  }
  if (moved[key]?.done || (job && job.key === key && job.sig === sig)) return;
  if (job?.timer) clearTimeout(job.timer);
  // Fill the rest of the window, earliest offsets first.
  let next = lo;
  const step = () => {
    const cur = moved[key];
    if (!cur || cur.sig !== sig) { job = null; return; }
    p = cur.p.slice();
    let n = 0;
    while (next <= hi && n < CHUNK) {
      if (p[next - lo] == null) { p[next - lo] = forecastAt(inp, next); n++; }
      next++;
    }
    const done = next > hi;
    moved = { ...moved, [key]: { key, sig, p, done } };
    job = done ? null : { key, sig, timer: setTimeout(step, 0) };
  };
  job = { key, sig, timer: setTimeout(step, 0) };
}

/** The screen defenders' cues for the moved players at an offset (null when nothing is moved). */
export function movedCues(t: MoveTarget, moves: Moves | null, off: number): { bd: DefenderCues; sd: DefenderCues } | null {
  if (!moves) return null;
  return cuesFromInputs(cachedInputs(t.model, t.screen, t.key, signature(moves), moves), off);
}

let inputsCache: { key: string; sig: string; inp: ScreenInputs } | null = null;
function cachedInputs(m: CoverageModel, s: ModelScreen, key: string, sig: string, moves: Moves): ScreenInputs {
  if (inputsCache?.key !== key || inputsCache.sig !== sig) inputsCache = { key, sig, inp: screenInputs(m, s, moves) };
  return inputsCache.inp;
}
