// The live screen-coverage model run in the browser, for the Move Players switch on the Screen Coverage Prediction card
// (owner, 2026-12-06).
//
// coverage_model_<game>.json is written by screen_coverage/01_scripts/04_site/09_export_move_players.R: the four
// networks trained without that game, their input scaling, and for each five-coverage screen its ten players'
// positions from −4 s to +2 s around the pick frame, the clock and in-game tendency inputs, and the live model's saved
// forecast at every eligible frame. Everything below is a line-by-line port of the R pipeline, so with no player moved
// it gives the saved forecast back (tests/coverage_model.test.ts):
//   positions   R/past_only.R ten_player_positions() (already applied in the file: the exact frame, else up to two
//               frames earlier, in the screen's possession only)
//   movement    R/past_only.R sequence_base(motion = "trailing")
//   pairs       R/pair_geometry.R pair_channels()
//   screen spot R/screen_spot.R spot_channels()
//   history     R/past_only.R seq_history(): now and every 0.2 s back to 0.8 s
//   context     clock and tendencies from the file, closeness and contact memory (R/past_only.R contact_memory())
//               from the positions
//   network     R/seq_transformer.R seq_heads_transformer (time first, split head with the 12 position inputs)
//   blend       02_models/04_blend_run.R: as turned and mirrored, weighted by the screener's y within 1 ft of the
//               middle (R/predictions.R orientation_weight())
// A moved player keeps his offset at every stored frame, so his path keeps its shape from the new spot.

import type { DefenderCues } from "./cues";

const SCHEMA = 1;
const base = `${import.meta.env?.BASE_URL ?? "./"}data/`;

interface RawTensor { shape: number | number[]; data: string }

/** The file as written (positions, inputs and forecasts are base64 little-endian arrays). */
export interface CoverageModelFile {
  schema_version: number;
  release: string;
  game: number;
  fps: number;
  hoop_x: number;
  calls: string[];
  offsets: [number, number];
  pos_offsets: [number, number];
  base_offsets: [number, number];
  k_steps: number;
  spacing: number;
  vlag: number;
  alag: number;
  max_speed: number;
  max_accel: number;
  hold_cap: number;
  dead: number;
  memory_window: number;
  blend_tau: number;
  roles: number[];
  feats: string[];
  flip: string[];
  masked: Record<string, string>;
  ctx_cols: string[];
  sw_cols: string[];
  norm: { mu: number[]; sdv: number[]; cmu: number[]; csd: number[] };
  nets: Record<string, RawTensor>[];
  screens: { id: string; f0: number; roster: number[]; sw: number[]; px: string; py: string; ctx: string; prob: string }[];
}

interface Linear { w: Float32Array; b: Float32Array; nOut: number; nIn: number }
interface LayerNorm { g: Float32Array; b: Float32Array }
interface AttentionLayer { wq: Linear; wk: Linear; wv: Linear; wo: Linear; n1: LayerNorm; n2: LayerNorm; ff0: Linear; ff2: Linear }
interface Net {
  embed: Linear; step: Float32Array; role: Float32Array;
  time: AttentionLayer[]; player: AttentionLayer[]; norm: LayerNorm;
  sw0: Linear; sw3: Linear; cov0: Linear; cov3: Linear;
}

/** One screen of the file, decoded. Positions are [offset][player] with NaN where the player is missing. */
export interface ModelScreen {
  id: string;
  f0: number;
  /** Ball handler, screener, the handler's defender, the screener's defender, then the other six (raw game ids). */
  roster: number[];
  sw: Float64Array;
  px: Float64Array;
  py: Float64Array;
  /** Clock and in-game tendency inputs per prediction offset (6 each), NaN where the frame has no row. */
  ctx: Float64Array;
  /** The live model's saved forecast per prediction offset (5 each), NaN where the frame is not eligible. */
  prob: Float64Array;
}

export interface CoverageModel {
  file: Omit<CoverageModelFile, "nets" | "screens">;
  nets: Net[];
  screens: Map<string, ModelScreen>;
  /** Feature index lookups for the inputs the networks read. */
  flipIdx: number[];
  maskIdx: [number, number][];
}

/** A drag: feet to add to a screen player's stored position at every frame (x toward the attacked hoop). */
export type Moves = Map<number, [number, number]>;

// ---- decoding -------------------------------------------------------------------------------------------------------

function bytesOf(b64: string): Uint8Array {
  const s = atob(b64);
  const out = new Uint8Array(s.length);
  for (let i = 0; i < s.length; i++) out[i] = s.charCodeAt(i);
  return out;
}
const f32 = (b64: string): Float32Array => {
  const b = bytesOf(b64);
  return new Float32Array(b.buffer, b.byteOffset, b.byteLength / 4);
};
/** Float32 values widened to Float64 (NaN kept). */
const f64 = (b64: string): Float64Array => Float64Array.from(f32(b64));
/** Int16 hundredths of a foot, −32768 for missing. */
function hundredths(b64: string): Float64Array {
  const b = bytesOf(b64);
  const v = new Int16Array(b.buffer, b.byteOffset, b.byteLength / 2);
  return Float64Array.from(v, (u) => (u === -32768 ? NaN : u / 100));
}

function decodeNet(raw: Record<string, RawTensor>): Net {
  const t = (name: string): Float32Array => {
    if (!raw[name]) throw new Error(`coverage model: missing weight ${name}`);
    return f32(raw[name].data);
  };
  const lin = (name: string): Linear => {
    const shape = ([] as number[]).concat(raw[`${name}.weight`].shape);
    return { w: t(`${name}.weight`), b: t(`${name}.bias`), nOut: shape[0], nIn: shape[1] };
  };
  const ln = (name: string): LayerNorm => ({ g: t(`${name}.weight`), b: t(`${name}.bias`) });
  const layer = (p: string): AttentionLayer => ({
    wq: lin(`${p}.wq`), wk: lin(`${p}.wk`), wv: lin(`${p}.wv`), wo: lin(`${p}.wo`), n1: ln(`${p}.norm1`), n2: ln(`${p}.norm2`),
    ff0: lin(`${p}.ff.0`), ff2: lin(`${p}.ff.2`),
  });
  const layers = (stem: string): AttentionLayer[] => {
    const out: AttentionLayer[] = [];
    while (raw[`${stem}.${out.length}.wq.weight`]) out.push(layer(`${stem}.${out.length}`));
    return out;
  };
  return {
    embed: lin("embed"), step: t("step_emb.weight"), role: t("role_emb.weight"),
    time: layers("time_layers"), player: layers("player_layers"), norm: ln("norm"),
    sw0: lin("sw_head.0"), sw3: lin("sw_head.3"), cov0: lin("cov_head.0"), cov3: lin("cov_head.3"),
  };
}

/** Decode a parsed file; throws on another schema. */
export function decodeCoverageModel(f: CoverageModelFile): CoverageModel {
  if (f.schema_version !== SCHEMA) throw new Error(`coverage_model_${f.game}.json has schema ${f.schema_version}, the viewer reads ${SCHEMA}`);
  const { nets, screens, ...file } = f;
  const idx = (name: string) => {
    const i = f.feats.indexOf(name);
    if (i < 0) throw new Error(`coverage model: no input ${name}`);
    return i;
  };
  const out = new Map<string, ModelScreen>();
  for (const s of screens) {
    out.set(s.id, { id: s.id, f0: s.f0, roster: s.roster, sw: Float64Array.from(s.sw), px: hundredths(s.px), py: hundredths(s.py),
                    ctx: f64(s.ctx), prob: f64(s.prob) });
  }
  return { file, nets: nets.map(decodeNet), screens: out, flipIdx: f.flip.map(idx),
           maskIdx: Object.entries(f.masked).map(([ch, flag]) => [idx(ch), idx(flag)]) };
}

const files = new Map<number, Promise<CoverageModel | null>>();

/** A game's model, fetched once (about 3 MB). Null when the file is missing or of another schema (the console says
 * why). */
export function loadCoverageModel(game: number): Promise<CoverageModel | null> {
  let p = files.get(game);
  if (!p) {
    p = fetch(`${base}coverage_model_${game}.json`)
      .then((r) => (r.ok ? (r.json() as Promise<CoverageModelFile>) : null))
      .then((f) => (f ? decodeCoverageModel(f) : null))
      .catch((e) => {
        console.error(e);
        return null;
      });
    files.set(game, p);
  }
  return p;
}

// ---- inputs -----------------------------------------------------------------------------------------------------------

/** Per stored frame, player and input, named as in the R caches. Values of absent players are 0 (present = 0). */
export interface StoredHistory {
  /** [base offset][player] per input name. */
  v: Record<string, Float64Array>;
  nBase: number;
}

const hoopDist = (hx: number, x: number, y: number) => Math.sqrt((hx - x) ** 2 + y * y);

/** The ten players' positions with the moves added (a moved player keeps his offset at every frame). */
export function movedPositions(s: ModelScreen, moves: Moves | null): { px: Float64Array; py: Float64Array } {
  if (!moves || !moves.size) return { px: s.px, py: s.py };
  const px = Float64Array.from(s.px), py = Float64Array.from(s.py);
  const n = px.length / 10;
  for (let j = 0; j < 10; j++) {
    const m = moves.get(s.roster[j]);
    if (!m) continue;
    for (let o = 0; o < n; o++) {
      px[o * 10 + j] += m[0];
      py[o * 10 + j] += m[1];
    }
  }
  return { px, py };
}

/** sequence_base(motion = "trailing"), pair_channels() and spot_channels() for one screen. */
export function storedHistory(m: CoverageModel, px: Float64Array, py: Float64Array): StoredHistory {
  const F = m.file, FPS = F.fps, HX = F.hoop_x;
  const [posLo] = F.pos_offsets, [baseLo, baseHi] = F.base_offsets;
  const nBase = baseHi - baseLo + 1;
  const lag = F.vlag, gap = F.alag;
  const P = (arr: Float64Array, o: number, j: number) => arr[(o - posLo) * 10 + j];
  const names = ["x", "y", "rel_x", "rel_y", "rel_h_x", "rel_h_y", "hoop_dist", "lvl", "vx", "vy", "speed", "accel", "lvl_v",
                 "lvl_hold", "present", ...["to_h_", "to_s_"].flatMap((p) => ["x", "y", "d", "vx", "vy", "close", "ok"].map((s) => p + s)),
                 "screen_set", "lvl_s", "lvl_v_s", "rel_sx", "rel_sy", "lvl_max", "lvl_min", "lvl_h",
                 ...["x", "y", "d", "vx", "vy", "close", "ok"].map((s) => "to_p_" + s)];
  const v: Record<string, Float64Array> = {};
  for (const n of names) v[n] = new Float64Array(nBase * 10);
  const at = (b: number, j: number) => b * 10 + j;

  // Movement (sequence_base): frames in order, since the level hold carries over.
  const hold = new Float64Array(10), sgnPrev = new Float64Array(10);
  const cap = (vx: number, vy: number) => Math.min(1, F.max_speed / Math.max(Math.sqrt(vx * vx + vy * vy), 1e-9));
  for (let b = 0; b < nBase; b++) {
    const o = baseLo + b;
    const sx = P(px, o, 1), sy = P(py, o, 1), hx = P(px, o, 0), hy = P(py, o, 0);
    const sx1 = P(px, o - lag, 1), sy1 = P(py, o - lag, 1);
    for (let j = 0; j < 10; j++) {
      const x = P(px, o, j), y = P(py, o, j), x1 = P(px, o - lag, j), y1 = P(py, o - lag, j);
      const xa = P(px, o - gap, j), ya = P(py, o - gap, j), xb = P(px, o - gap - lag, j), yb = P(py, o - gap - lag, j);
      let vx = (x - x1) / (lag / FPS), vy = (y - y1) / (lag / FPS);
      let vx1 = (xa - xb) / (lag / FPS), vy1 = (ya - yb) / (lag / FPS);
      const k = cap(vx, vy), k1 = cap(vx1, vy1);
      vx *= k; vy *= k; vx1 *= k1; vy1 *= k1;
      const sp = Math.sqrt(vx * vx + vy * vy), sp1 = Math.sqrt(vx1 * vx1 + vy1 * vy1);
      const accel = Math.min(F.max_accel, Math.max(-F.max_accel, (sp - sp1) / (gap / FPS)));
      const lvl = hoopDist(HX, x, y) - hoopDist(HX, sx, sy);
      const lvl1 = hoopDist(HX, x1, y1) - hoopDist(HX, sx1, sy1);
      const sg = Number.isNaN(lvl) ? NaN : lvl > F.dead ? 1 : lvl < -F.dead ? -1 : 0;
      hold[j] = !Number.isNaN(sg) && sg === sgnPrev[j] ? Math.min(F.hold_cap, hold[j] + 1 / FPS) : 0;
      sgnPrev[j] = Number.isNaN(sg) ? 99 : sg;
      const present = !Number.isNaN(x) && !Number.isNaN(x1) && !Number.isNaN(xa) && !Number.isNaN(xb);
      const vals: Record<string, number> = {
        x, y, rel_x: x - sx, rel_y: y - sy, rel_h_x: x - hx, rel_h_y: y - hy, hoop_dist: hoopDist(HX, x, y), lvl, vx, vy,
        speed: sp, accel, lvl_v: (lvl - lvl1) / (lag / FPS), lvl_hold: hold[j],
      };
      for (const n in vals) v[n][at(b, j)] = present && !Number.isNaN(vals[n]) ? vals[n] : 0;
      v.present[at(b, j)] = present ? 1 : 0;
    }
  }

  // Pairs (pair_channels, over the trailing velocity span): each screen defender to the handler and to the screener.
  const dt = lag / FPS;
  for (let b = 0; b < nBase; b++) {
    for (const r of [2, 3]) {
      for (const [a, pre] of [[0, "to_h_"], [1, "to_s_"]] as const) {
        const ok = v.present[at(b, a)] === 1 && v.present[at(b, r)] === 1;
        const pxx = v.x[at(b, a)] - v.x[at(b, r)], pyy = v.y[at(b, a)] - v.y[at(b, r)];
        const rvx = v.vx[at(b, a)] - v.vx[at(b, r)], rvy = v.vy[at(b, a)] - v.vy[at(b, r)];
        const d = Math.sqrt(pxx * pxx + pyy * pyy), d1 = Math.sqrt((pxx - rvx * dt) ** 2 + (pyy - rvy * dt) ** 2);
        const vals: Record<string, number> = { x: pxx, y: pyy, d, vx: rvx, vy: rvy, close: (d1 - d) / dt };
        for (const s in vals) v[pre + s][at(b, r)] = ok ? vals[s] : 0;
        v[pre + "ok"][at(b, r)] = ok ? 1 : 0;
      }
    }
  }

  // Screen spot (spot_channels): the screener at the pick frame, else his last tracked position before it.
  const b0 = -baseLo;
  let spotX = NaN, spotY = NaN;
  for (let b = 0; b <= b0; b++) {
    if (v.present[at(b, 1)] === 1) { spotX = v.x[at(b, 1)]; spotY = v.y[at(b, 1)]; }
  }
  const hasSpot = !Number.isNaN(spotX), spotHd = hoopDist(HX, spotX, spotY);
  const runMax = new Float64Array(10).fill(NaN), runMin = new Float64Array(10).fill(NaN);
  const h0 = Float64Array.from({ length: 10 }, (_, j) => v.lvl_hold[at(b0, j)]);
  for (let b = 0; b < nBase; b++) {
    const after = baseLo + b >= 0;
    for (let j = 0; j < 10; j++) {
      const i = at(b, j), pres = v.present[i] === 1;
      const use = after && hasSpot && pres;
      const X = v.x[i], Y = v.y[i], VX = v.vx[i], VY = v.vy[i], HD = hoopDist(HX, X, Y);
      const z = (u: number) => (pres && !Number.isNaN(u) ? u : 0);
      v.screen_set[i] = z(after ? 1 : 0);
      v.lvl_s[i] = z(use ? HD - spotHd : v.lvl[i]);
      v.lvl_v_s[i] = z(use ? (HD - hoopDist(HX, X - VX * dt, Y - VY * dt)) / dt : v.lvl_v[i]);
      v.rel_sx[i] = z(use ? X - spotX : v.rel_x[i]);
      v.rel_sy[i] = z(use ? Y - spotY : v.rel_y[i]);
      // Highest and lowest lvl_s since the pick frame, the current level before it.
      let mx = v.lvl[i], mn = v.lvl[i];
      if (after && use) {
        const ls = v.lvl_s[i];
        runMax[j] = Number.isNaN(runMax[j]) ? ls : Math.max(runMax[j], ls);
        runMin[j] = Number.isNaN(runMin[j]) ? ls : Math.min(runMin[j], ls);
        mx = runMax[j]; mn = runMin[j];
      }
      v.lvl_max[i] = z(mx);
      v.lvl_min[i] = z(mn);
      const hdH = hoopDist(HX, v.x[at(b, 0)], v.y[at(b, 0)]);
      v.lvl_h[i] = pres && v.present[at(b, 0)] === 1 ? z(HD - hdH) : 0;
    }
  }
  // Level hold frozen at its pick-frame value from then on (after the lvl_s pass, which reads the movement values).
  for (let b = b0; b < nBase; b++) {
    for (let j = 0; j < 10; j++) if (v.present[at(b, j)] === 1) v.lvl_hold[at(b, j)] = h0[j];
  }
  // The spot pair on the two screen defenders, the spot standing still; a copy of to_s_* before the screen.
  for (let b = 0; b < nBase; b++) {
    const after = baseLo + b >= 0;
    for (const r of [2, 3]) {
      const i = at(b, r), use = after && hasSpot && v.present[i] === 1;
      const pxx = spotX - v.x[i], pyy = spotY - v.y[i], rvx = -v.vx[i], rvy = -v.vy[i];
      const d = Math.sqrt(pxx * pxx + pyy * pyy), d1 = Math.sqrt((pxx - rvx * dt) ** 2 + (pyy - rvy * dt) ** 2);
      const vals: Record<string, number> = { x: pxx, y: pyy, d, vx: rvx, vy: rvy, close: (d1 - d) / dt };
      const ok = use ? 1 : v.to_s_ok[i];
      for (const s in vals) {
        const u = use ? vals[s] : v["to_s_" + s][i];
        v["to_p_" + s][i] = Number.isNaN(u) || ok === 0 ? 0 : u;
      }
      v.to_p_ok[i] = ok;
    }
  }
  return { v, nBase };
}

/** The six context inputs that need positions: closeness and the contact memory at a prediction offset. */
function contact(m: CoverageModel, px: Float64Array, py: Float64Array, off: number): { closeness: number; hsMin: number; since: number } {
  const [posLo] = m.file.pos_offsets, k = off - posLo, W = m.file.memory_window;
  // sqrt(dx² + dy²) as in R, not Math.hypot: the two can round apart in the last digit, which can flip a near tie
  // for the closest frame (game 178442, pick 4-123, frames -50 and -49).
  const d = (o: number) => {
    const dx = px[o * 10] - px[o * 10 + 1], dy = py[o * 10] - py[o * 10 + 1];
    return Math.sqrt(dx * dx + dy * dy);
  };
  const dNow = d(k);
  let best = NaN, at = -1;
  for (let i = 0; i <= W; i++) {
    const u = d(k - W + i);
    if (!Number.isNaN(u) && (Number.isNaN(best) || u < best)) { best = u; at = i; }
  }
  return { closeness: 1 / (1 + dNow / 5), hsMin: Number.isNaN(best) ? dNow : best, since: Number.isNaN(best) ? 0 : (W - at) / m.file.fps };
}

// ---- network ----------------------------------------------------------------------------------------------------------

function linear(L: Linear, x: Float64Array, xOff: number, out: Float64Array, oOff: number): void {
  const { w, b, nOut, nIn } = L;
  for (let o = 0; o < nOut; o++) {
    let s = b[o];
    const r = o * nIn;
    for (let i = 0; i < nIn; i++) s += w[r + i] * x[xOff + i];
    out[oOff + o] = s;
  }
}

function layerNorm(N: LayerNorm, x: Float64Array, xOff: number, out: Float64Array, oOff: number, d: number): void {
  let mean = 0;
  for (let i = 0; i < d; i++) mean += x[xOff + i];
  mean /= d;
  let v = 0;
  for (let i = 0; i < d; i++) v += (x[xOff + i] - mean) ** 2;
  const inv = 1 / Math.sqrt(v / d + 1e-5);
  for (let i = 0; i < d; i++) out[oOff + i] = (x[xOff + i] - mean) * inv * N.g[i] + N.b[i];
}

/** One pre-norm attention layer (kickout_transformer/01_scripts/R/transformer.R) over T rows of width d, in place.
 * With `firstOnly` only row 0 is updated (all the next step reads after the last time layer). */
function attention(Lr: AttentionLayer, x: Float64Array, T: number, d: number, heads: number, firstOnly: boolean): void {
  const dk = d / heads, z = new Float64Array(T * d), q = new Float64Array(T * d), k = new Float64Array(T * d), v = new Float64Array(T * d);
  for (let t = 0; t < T; t++) {
    layerNorm(Lr.n1, x, t * d, z, t * d, d);
    linear(Lr.wk, z, t * d, k, t * d);
    linear(Lr.wv, z, t * d, v, t * d);
  }
  const rows = firstOnly ? 1 : T;
  for (let t = 0; t < rows; t++) linear(Lr.wq, z, t * d, q, t * d);
  const mixed = new Float64Array(d), sc = new Float64Array(T), o = new Float64Array(d), z2 = new Float64Array(d);
  const hid = new Float64Array(Lr.ff0.nOut), ffo = new Float64Array(d);
  const scale = 1 / Math.sqrt(dk);
  for (let t = 0; t < rows; t++) {
    for (let h = 0; h < heads; h++) {
      let mx = -Infinity;
      for (let u = 0; u < T; u++) {
        let s = 0;
        for (let e = 0; e < dk; e++) s += q[t * d + h * dk + e] * k[u * d + h * dk + e];
        sc[u] = s * scale;
        if (sc[u] > mx) mx = sc[u];
      }
      let tot = 0;
      for (let u = 0; u < T; u++) { sc[u] = Math.exp(sc[u] - mx); tot += sc[u]; }
      for (let e = 0; e < dk; e++) {
        let s = 0;
        for (let u = 0; u < T; u++) s += sc[u] * v[u * d + h * dk + e];
        mixed[h * dk + e] = s / tot;
      }
    }
    linear(Lr.wo, mixed, 0, o, 0);
    for (let i = 0; i < d; i++) x[t * d + i] += o[i];
    layerNorm(Lr.n2, x, t * d, z2, 0, d);
    linear(Lr.ff0, z2, 0, hid, 0);
    for (let i = 0; i < hid.length; i++) if (hid[i] < 0) hid[i] = 0;
    linear(Lr.ff2, hid, 0, ffo, 0);
    for (let i = 0; i < d; i++) x[t * d + i] += ffo[i];
  }
}

const logSigmoid = (x: number) => (x >= 0 ? -Math.log1p(Math.exp(-x)) : x - Math.log1p(Math.exp(x)));

/** The five joint coverage probabilities from one network: hist [10 players][steps][inputs] standardised, ctx
 * standardised, sw the 12 position inputs (seq_heads_transformer forward, then joint_logp). */
function forward(net: Net, m: CoverageModel, hist: Float64Array, ctx: Float64Array, sw: Float64Array): number[] {
  const nF = m.file.feats.length, T = m.file.k_steps, d = net.embed.nOut, heads = 4;
  const rowsOut = new Float64Array(10 * d);
  const seq = new Float64Array(T * d);
  for (let p = 0; p < 10; p++) {
    const role = (m.file.roles[p] - 1) * d;
    for (let t = 0; t < T; t++) {
      linear(net.embed, hist, (p * T + t) * nF, seq, t * d);
      for (let i = 0; i < d; i++) seq[t * d + i] += net.step[t * d + i] + net.role[role + i];
    }
    net.time.forEach((L, i) => attention(L, seq, T, d, heads, i === net.time.length - 1));
    for (let i = 0; i < d; i++) rowsOut[p * d + i] = seq[i];
  }
  net.player.forEach((L) => attention(L, rowsOut, 10, d, heads, false));
  const nCtx = ctx.length, read = new Float64Array(4 * d + nCtx + sw.length);
  for (let p = 0; p < 4; p++) layerNorm(net.norm, rowsOut, p * d, read, p * d, d);
  read.set(ctx, 4 * d);
  read.set(sw, 4 * d + nCtx);
  const hid = new Float64Array(net.sw0.nOut), one = new Float64Array(1), two = new Float64Array(2);
  linear(net.sw0, read, 0, hid, 0);
  for (let i = 0; i < hid.length; i++) if (hid[i] < 0) hid[i] = 0;
  linear(net.sw3, hid, 0, one, 0);
  const covIn = read.subarray(0, 4 * d + nCtx), hid2 = new Float64Array(net.cov0.nOut);
  linear(net.cov0, covIn, 0, hid2, 0);
  for (let i = 0; i < hid2.length; i++) if (hid2[i] < 0) hid2[i] = 0;
  linear(net.cov3, hid2, 0, two, 0);
  const ls = logSigmoid(one[0]), lns = logSigmoid(-one[0]), lu = logSigmoid(two[0]), lo = logSigmoid(-two[0]);
  const lsh = logSigmoid(two[1]), lsf = logSigmoid(-two[1]);
  return [lns + lo + lsh, lns + lo + lsf, lns + lu + lsf, lns + lu + lsh, ls].map(Math.exp);
}

// ---- one screen -------------------------------------------------------------------------------------------------------

/** A screen's inputs with the current moves, ready to forecast any prediction offset. */
export interface ScreenInputs {
  m: CoverageModel;
  s: ModelScreen;
  px: Float64Array;
  py: Float64Array;
  hist: StoredHistory;
}

export function screenInputs(m: CoverageModel, s: ModelScreen, moves: Moves | null): ScreenInputs {
  const { px, py } = movedPositions(s, moves);
  return { m, s, px, py, hist: storedHistory(m, px, py) };
}

/** Whether the live model has a forecast at this offset from the pick frame (eligible in the export). */
export function eligibleAt(s: ModelScreen, m: CoverageModel, off: number): boolean {
  const k = off - m.file.offsets[0];
  return k >= 0 && off <= m.file.offsets[1] && !Number.isNaN(s.prob[k * 5]);
}

/** The saved forecast at an offset, or null. */
export function savedAt(s: ModelScreen, m: CoverageModel, off: number): number[] | null {
  if (!eligibleAt(s, m, off)) return null;
  const k = (off - m.file.offsets[0]) * 5;
  return Array.from(s.prob.subarray(k, k + 5));
}

/** The two screen defenders' cues at an offset (as coverage_cues.json, 04_site/02_export_cues.R: depth, and the
 * distance to the handler and to the screener with its closing speed), from the inputs with the current moves, to a
 * tenth. Null where not measured. */
export function cuesFromInputs(inp: ScreenInputs, off: number): { bd: DefenderCues; sd: DefenderCues } | null {
  const b = off - inp.m.file.base_offsets[0];
  if (b < 0 || b >= inp.hist.nBase) return null;
  const v = inp.hist.v, tenth = (u: number) => Math.round(u * 10) / 10;
  const one = (r: number): DefenderCues => {
    const i = b * 10 + r, h = v.to_h_ok[i] === 1, s = v.to_s_ok[i] === 1;
    return { depth: v.present[i] === 1 ? tenth(v.lvl[i]) : null,
             toHandler: h ? tenth(v.to_h_d[i]) : null, onHandler: h ? tenth(v.to_h_close[i]) : null,
             toScreener: s ? tenth(v.to_s_d[i]) : null, onScreener: s ? tenth(v.to_s_close[i]) : null };
  };
  return { bd: one(2), sd: one(3) };
}

/** The blended forecast of the five joint coverages at an offset from the pick frame, or null where the live model
 * has none. */
export function forecastAt(inp: ScreenInputs, off: number): number[] | null {
  const { m, s, hist } = inp;
  if (!eligibleAt(s, m, off)) return null;
  const F = m.file, nF = F.feats.length, T = F.k_steps;
  const b = off - F.base_offsets[0];
  // History [player][step][input] as stored (turned), with the step k frames back.
  const rawH = new Float64Array(10 * T * nF);
  const cols = F.feats.map((f) => hist.v[f]);
  for (let p = 0; p < 10; p++) {
    for (let t = 0; t < T; t++) {
      const bb = b - t * F.spacing;
      for (let f = 0; f < nF; f++) rawH[(p * T + t) * nF + f] = cols[f][bb * 10 + p];
    }
  }
  // Context: clock and tendencies from the file, the rest from the positions.
  const k = off - F.offsets[0], c = contact(m, inp.px, inp.py, off);
  const ctxRaw = [...Array.from(s.ctx.subarray(k * 6, k * 6 + 6)), c.closeness, c.hsMin, c.since];
  const ctx = Float64Array.from(ctxRaw, (u, i) => (u - F.norm.cmu[i]) / F.norm.csd[i]);
  const side = (mirror: boolean): number[] => {
    const h = Float64Array.from(rawH);
    if (mirror) for (let r = 0; r < 10 * T; r++) for (const f of m.flipIdx) h[r * nF + f] = -h[r * nF + f];
    const zt = new Float64Array(h.length);
    for (let r = 0; r < 10 * T; r++) {
      for (let f = 0; f < nF; f++) zt[r * nF + f] = (h[r * nF + f] - F.norm.mu[f]) / F.norm.sdv[f];
      for (const [ch, flag] of m.maskIdx) zt[r * nF + ch] *= h[r * nF + flag];
    }
    const tot = [0, 0, 0, 0, 0];
    for (const net of m.nets) forward(net, m, zt, ctx, s.sw).forEach((u, j) => (tot[j] += u));
    return tot.map((u) => u / m.nets.length);
  };
  const scrY = hist.v.y[b * 10 + 1];
  const w = Math.min(1, Math.max(0, 0.5 + scrY / (2 * F.blend_tau)));
  const turned = side(false), mirrored = side(true);
  return turned.map((u, j) => u * w + mirrored[j] * (1 - w));
}
