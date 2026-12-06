// The screen defenders' observed cues, shown beside each defender's options on the Screen Coverage Prediction card
// (CoveragePanel.svelte, coverage product plan Phase 7, 2026-11-28).
//
// coverage_cues.json is written by screen_coverage/01_scripts/04_site/02_export_cues.R. For every five-coverage screen, at
// every frame from 2 s before the pick frame to 1.5 s after it, it holds for the ball handler's defender (bd) and the
// screener's defender (sd):
//   lvl   depth, feet farther from the rim than the screener (+ higher, − deeper)
//   h_d   feet to the ball handler        h_c  closing speed on him over the last 0.08 s, ft/s (+ closing, − opening)
//   s_d   feet to the screener            s_c  closing speed on the screener, ft/s
// all in tenths, null where not measured. They are the numbers the live model reads, from that frame and the 0.08 s
// before it only. The file holds measurements only: no forecast, no recorded coverage, no stop.

export const CUES_SCHEMA = 1;

export interface CueSeries { lvl: (number | null)[]; h_d: (number | null)[]; h_c: (number | null)[]; s_d: (number | null)[]; s_c: (number | null)[] }
export interface CueScreen {
  id: string; f0: number;
  /** Ball handler, screener, the handler's defender and the screener's defender (raw game ids). */
  h: number; s: number; bd_id: number; sd_id: number;
  bd: CueSeries; sd: CueSeries;
}
export interface CuesFile { schema_version: number; cues: string; fps: number; offsets: [number, number]; generated: string; possessions: Record<string, CueScreen[]> }

/** One defender's cues at a frame, in feet and feet per second (null where not measured). */
export interface DefenderCues { depth: number | null; toHandler: number | null; onHandler: number | null; toScreener: number | null; onScreener: number | null }
export interface CuesRead { screen: CueScreen; t: number; bd: DefenderCues; sd: DefenderCues }

const base = `${import.meta.env.BASE_URL}data/`;
let file: Promise<CuesFile | null> | null = null;

/** Fetched once, with the card; null when the file has not been exported or has another schema. */
export function loadCues(): Promise<CuesFile | null> {
  file ??= fetch(`${base}coverage_cues.json`, { cache: "no-cache" })
    .then((r) => (r.ok ? (r.json() as Promise<CuesFile>) : null))
    .then((f) => {
      if (f && f.schema_version !== CUES_SCHEMA) {
        console.error(`coverage_cues.json has schema ${f.schema_version}, the viewer reads ${CUES_SCHEMA}: rerun screen_coverage/01_scripts/04_site/02_export_cues.R`);
        return null;
      }
      return f;
    })
    .catch(() => null);
  return file;
}

const tenth = (v: number | null | undefined) => (v == null ? null : v / 10);
const at = (s: CueSeries, i: number): DefenderCues => ({
  depth: tenth(s.lvl[i]), toHandler: tenth(s.h_d[i]), onHandler: tenth(s.h_c[i]), toScreener: tenth(s.s_d[i]), onScreener: tenth(s.s_c[i]),
});

/** Both screen defenders' cues at a frame for the screen with pick frame f0 (the one the coverage read follows), or
 * null without that screen or outside its −2 s to +1.5 s window. */
export function cuesAt(cues: CuesFile, possession: string, frame: number, f0: number | null): CuesRead | null {
  const s = f0 == null ? null : cues.possessions[possession]?.find((q) => q.f0 === f0);
  if (!s) return null;
  const [lo, hi] = cues.offsets;
  const o = Math.round(frame - s.f0);
  if (o < lo || o > hi) return null;
  return { screen: s, t: o / cues.fps, bd: at(s.bd, o - lo), sd: at(s.sd, o - lo) };
}
