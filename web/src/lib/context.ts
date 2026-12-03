// Text for the annotation cards beside the court and the trace panel's hover card: shot details, possession
// context, tracking quality and season figures. Pure, so the tests can run it in Node.

import { clock } from "./geometry";
import { gapAt, motion, stretch } from "./motion";
import { HOOP_X } from "./court";
import { courtRegion } from "./regions";
import { cutTitle } from "./cuts";
import type { AnnChance, AnnCloseout, AnnCut, AnnDrive, AnnRebound, AnnScreen, AnnShot, Play, PlayerTrack, SeasonFigures } from "./types";

export interface Line {
  k: string;
  v: string;
  /** Optional colour of the value. */
  tone?: string;
  /** The value may wrap onto more lines (the card keeps its other lines' width). */
  wrap?: boolean;
  /** A subheader that starts a new group of lines (`k` is its text, `v` is empty). */
  head?: boolean;
}

/** A subheader line for the cards. */
export const head = (k: string): Line => ({ k, v: "", head: true });

/** Contest levels from open to blocked, and the colour each is drawn in (markers and card). */
export const CONTEST_COLORS: Record<string, string> = {
  open: "#2FAE5A", light: "#9BC53D", average: "#EEC23A", plus: "#F07C2A", blocked: "#E04848",
};

const START_LABELS: Record<string, string> = {
  DEFOB: "Inbound after a defensive out of bounds", FGDRB: "Defensive rebound of a missed shot",
  FGORB: "Offensive rebound of a missed shot", FTDRB: "Defensive rebound of a missed free throw",
  FTORB: "Offensive rebound of a missed free throw", JMP: "Jump ball", TO: "Live-ball turnover (steal)",
  FTM: "Inbound after a made free throw", FGM: "Inbound after a made basket",
};

const COVERAGE: Record<string, string> = {
  ice: "ICE", switch: "switch", over: "over", under: "under", blitz: "blitz", drop: "drop", show: "show",
  trail: "trail", whip: "whip", ride: "ride", "top lock": "top lock", jam: "jam",
};

/** camelCase as lower-case words: "dribblePullUp" → "dribble pull up". */
export const words = (s: string): string => s.replace(/([a-z])([A-Z])/g, "$1 $2").toLowerCase();

const MINOR = new Set(["a", "and", "by", "for", "from", "in", "of", "on", "the", "to", "vs"]);
/** Title Case, leaving short joining words lower case after the first word: "catch and shoot" → "Catch and Shoot". */
export const titleCase = (s: string): string =>
  s.split(" ").map((w, i) => (i && MINOR.has(w.toLowerCase()) ? w.toLowerCase() : w.charAt(0).toUpperCase() + w.slice(1))).join(" ");

/** A court region in Title Case: "left wing three" → "Left Wing Three", "ra" → "Restricted Area", "middle three" →
 * "ATB Three" (above the break). */
export const regionName = (r: string): string =>
  r === "ra" ? "Restricted Area" : r === "middle three" ? "ATB Three" : titleCase(r);

export function playerOf(play: Play, pid: number | undefined): PlayerTrack | undefined {
  return pid == null ? undefined : play.players.find((p) => p.id === pid);
}

/** "#11 Valtonen", or "unknown" for an id missing from the play's tracking. */
export function nameOf(play: Play, pid: number | undefined): string {
  const p = playerOf(play, pid);
  return p ? `#${p.jersey} ${p.last}` : "unknown";
}

/** Index of the last frame at or before `f` (0 before the first). */
export function frameIndex(play: Play, f: number): number {
  let lo = 0, hi = play.frames.length - 1;
  if (hi < 0 || f <= play.frames[0]) return 0;
  while (lo < hi) {
    const mid = (lo + hi + 1) >> 1;
    if (play.frames[mid] <= f) lo = mid; else hi = mid - 1;
  }
  return lo;
}

/** Coverage words for a screen, or "" when none was called on either player. */
export function coverageText(s: AnnScreen): string {
  const parts = [s.covUse, s.covScr].map((c) => (c && c !== "none" ? COVERAGE[c] ?? c : null));
  if (!parts[0] && !parts[1]) return "";
  return parts.map((c) => c ?? "–").join(" / ");
}

export const SCREEN_NAMES: Record<AnnScreen["kind"], string> = { pick: "Pick", handoff: "Handoff", off_ball_screen: "Screen" };

const madeOf = (shot: AnnShot): string =>
  `${shot.made ? "Made" : "Missed"} ${shot.three ? 3 : 2}`;   // a block is the title's badge

/** The shot released most recently at or before frame `f`, if any. */
export function lastShot(play: Play, f: number): AnnShot | null {
  let out: AnnShot | null = null;
  for (const s of play.ann?.shots ?? []) if (s.f <= f) out = s;
  return out;
}

/** A region without its two or three: "left corner three" → "Left Corner", "middle three" → "Top", "middle two" →
 * "Middle", "ra" → "Restricted Area". */
export const placeName = (r: string): string => regionName(r).replace(/ (Two|Three)$/, "").replace(/^ATB$/, "Top");

/** The shooter's angle to the basket, in whole degrees from the line through the basket at right angles to the
 * baseline: 0° straight on, 90° level with the basket along the baseline (either side; the region names it). */
export function shotAngle(shot: AnnShot): string {
  if (Number.isNaN(shot.x) || Number.isNaN(shot.y)) return "–";
  return `${Math.round((Math.atan2(Math.abs(shot.y), HOOP_X - shot.x) * 180) / Math.PI)}°`;
}

// ---- season figures ------------------------------------------------------------------------------

export type Season = Record<string, SeasonFigures>;

export const seasonOf = (season: Season | null, p: PlayerTrack | undefined): SeasonFigures | null =>
  season && p?.canon != null && p.team != null ? season[`${p.canon}:${p.team}`] ?? null : null;

const share = (made: number, n: number): string => (n ? `${Math.round((100 * made) / n)}%` : "–");
const efg = (t: [number, number, number] | undefined): string =>
  t && t[0] ? `eFG% ${Math.round((100 * (t[1] + 0.5 * t[2])) / t[0])}% (${t[0]})` : "–";
const ppp = (pair: [number, number] | undefined): string =>
  pair && pair[0] ? `${(pair[1] / pair[0]).toFixed(2)} PPP (${pair[0]})` : "–";

const ZONE_OF_REGION: Record<string, keyof NonNullable<SeasonFigures["zone"]>> = {
  ra: "ra", key: "paint", "left corner two": "mid", "right corner two": "mid", "left wing two": "mid",
  "right wing two": "mid", "middle two": "mid", "left corner three": "c3", "right corner three": "c3",
  "left wing three": "ab3", "right wing three": "ab3", "middle three": "ab3",
};

/** A player's season in a few lines (offense only: the aggregates have no defensive figures). */
export function seasonLines(fig: SeasonFigures | null): Line[] {
  if (!fig) return [{ k: "Season", v: "No season row" }];
  const lines: Line[] = [];
  if (fig.g != null) lines.push({ k: "Games", v: String(fig.g) });
  if (fig.fg) lines.push({ k: "FG", v: `${fig.fg[1]}/${fig.fg[0]} (${share(fig.fg[1], fig.fg[0])}) · ${efg(fig.fg).replace(/ \(\d+\)$/, "")}` });
  if (fig.cns) lines.push({ k: "Catch and Shoot", v: efg(fig.cns) });
  if (fig.od) lines.push({ k: "Off the Dribble", v: efg(fig.od) });
  if (fig.drives?.[0]) lines.push({ k: "Drives", v: `${share(fig.drives[1], fig.drives[0])} successful (${fig.drives[0]})` });
  if (fig.handler?.[0]) lines.push({ k: "Pick Handler", v: ppp(fig.handler) });
  if (fig.screener?.[0]) lines.push({ k: "Pick Screener", v: ppp(fig.screener) });
  return lines;
}

/** The shooter's season from the shot's zone (the aggregates' coarser zones: restricted area, paint, mid-range, corner
 * three, above-the-break three), e.g. "13/25 (52%)". The card shows it under the shot's Region. */
export function shotSeasonLine(fig: SeasonFigures | null, shot: AnnShot): Line | null {
  const zone = shot.region ? ZONE_OF_REGION[shot.region] : undefined;
  const pair = zone && fig?.zone?.[zone];
  if (!zone || !pair) return null;
  return { k: "Season", v: `${pair[1]}/${pair[0]} (${share(pair[1], pair[0])})` };
}

/** Season points per pick for both players against the coverage called on each (picks only). */
export function screenSeasonLines(play: Play, season: Season | null, s: AnnScreen): Line[] {
  if (s.kind !== "pick" || !season) return [];
  const out: Line[] = [];
  const add = (pid: number, role: "handler" | "screener", cov: string | undefined) => {
    const fig = seasonOf(season, playerOf(play, pid));
    const pair = cov && cov !== "none" ? fig?.[role === "handler" ? "handlerVs" : "screenerVs"]?.[cov] : fig?.[role];
    if (pair?.[0]) out.push({ k: `${nameOf(play, pid)}, ${titleCase(role)}`, v: `${ppp(pair)}${cov && cov !== "none" ? ` vs ${COVERAGE[cov] ?? cov}` : ""}` });
  };
  add(s.use, "handler", s.covUse);
  add(s.scr, "screener", s.covScr);
  return out;
}

// ---- shot card -----------------------------------------------------------------------------------

const MUTED = "#93A0B8";

export interface Card {
  title: string;
  /** The player, at the title line's right end (the shot card's shooter). */
  who?: string;
  tone?: string;
  /** A badge beside the title (a blocked shot's "Blocked"). */
  flag?: string;
  lines: Line[];
}

/** Who passed to the shooter (SkillCorner's passerId), and whether that pass was a potential assist (SkillCorner's
 * assistOpp: the shot was assisted, or came within 3 s of the catch), made or missed. */
export function passLines(play: Play, shot: AnnShot): Line[] {
  const from = shot.passer != null ? nameOf(play, shot.passer) : null;
  return [
    { k: "Pass", v: from ?? "None" },   // the passer's name alone (no "From", to keep the card narrow)
    { k: "Potential Assist", v: from && (shot.assisted || shot.ao) ? "Yes" : "No" },
  ];
}

/** The shooter's speed at release (ft/s, lightly smoothed as in motion.ts), from the tracking; null when he is not tracked
 * then. */
export function shooterSpeed(play: Play, shot: AnnShot): number | null {
  const j = play.players.findIndex((p) => p.id === shot.pid);
  if (j < 0) return null;
  const i = frameIndex(play, shot.f);
  if (Math.abs(play.frames[i] - shot.f) > 2) return null;
  const v = motion(play).speed[j][i];
  return Number.isNaN(v) ? null : v;
}

/** The shooter's gap to the nearest defender (whoever is nearest then) at frame f, ft, from the tracking; null when he
 * or no defender is tracked within 2 frames of it. */
function nearestDefGap(play: Play, pid: number, f: number): number | null {
  const i = frameIndex(play, f);
  const p = playerOf(play, pid);
  if (!p || Math.abs(play.frames[i] - f) > 2 || Number.isNaN(p.x[i])) return null;
  let best = Infinity;
  for (const q of play.players) {
    if (q.role !== "def" || Number.isNaN(q.x[i])) continue;
    best = Math.min(best, Math.hypot(q.x[i] - p.x[i], q.y[i] - p.y[i]));
  }
  return Number.isFinite(best) ? best : null;
}

/** Space Created: how much the shooter's gap to the nearest defender grew (+) or shrank (−) over the second before the
 * release (ft), as the Player Tracking tab's Separation Change, 1 s. The nearest defender can be a different man at
 * the two moments (a help defender rotating over counts against him). Null where either moment is untracked. */
export function spaceCreated(play: Play, shot: AnnShot): number | null {
  const now = nearestDefGap(play, shot.pid, shot.f), before = nearestDefGap(play, shot.pid, shot.f - 25);
  return now == null || before == null ? null : now - before;
}

// Created From: how long before the release an action can still count as having set the shot up (3 s).
const CREATED_WINDOW = 75;

/** The action that set the shot up: the latest one the shooter was part of in the 3 s before his release, as the ball
 * handler, cutter or receiver of a screen (or the screener of a pick or handoff, rolling or popping), the driver, the
 * ballhandler of an isolation, post-up or closeout, or the cutter of a cut (a crash is not one). "None" when there was
 * no such action. */
export function createdFrom(play: Play, shot: AnnShot): string {
  const ann = play.ann;
  if (!ann) return "–";
  const inWindow = (f: number) => f <= shot.f && f >= shot.f - CREATED_WINDOW;
  const SCREEN_WORD: Record<AnnScreen["kind"], string> = { pick: "Pick", handoff: "Handoff", off_ball_screen: "Off-ball Screen" };
  const found: { f: number; name: string }[] = [
    ...ann.screens.filter((s) => inWindow(s.f) && (s.use === shot.pid || (s.kind !== "off_ball_screen" && s.scr === shot.pid)))
      .map((s) => ({ f: s.f, name: SCREEN_WORD[s.kind] })),
    ...ann.drives.filter((d) => inWindow(d.f) && d.pid === shot.pid).map((d) => ({ f: d.f, name: "Drive" })),
    ...(ann.solos ?? []).filter((s) => inWindow(s.f) && s.pid === shot.pid).map((s) => ({ f: s.f, name: s.kind === "post" ? "Post-up" : "Isolation" })),
    ...ann.closeouts.filter((c) => inWindow(c.f) && c.pid === shot.pid).map((c) => ({ f: c.f, name: "Closeout" })),
    ...(ann.cuts ?? []).filter((c) => inWindow(c.f) && c.pid === shot.pid && c.crash == null).map((c) => ({ f: c.f, name: cutTitle(c) })),
  ];
  if (!found.length) return "None";
  return found.reduce((a, b) => (b.f >= a.f ? b : a)).name;
}

/** "1st", "2nd", "3rd", "4th", ..., "11th", "21st". */
const ordinal = (n: number): string => {
  const t = n % 100, u = n % 10;
  return `${n}${t >= 11 && t <= 13 ? "th" : u === 1 ? "st" : u === 2 ? "nd" : u === 3 ? "rd" : "th"}`;
};

/** SkillCorner xPoints: shot quality (0-100) / 100 × the shot's value. */
export const xPointsOf = (shot: AnnShot): number | null => (shot.sq == null ? null : (shot.sq * (shot.three ? 3 : 2)) / 100);

/** Percentile (0-100) of an xPoints value among the tracked games' FGA (sorted), counting ties as half. */
export function xPointsPercentile(xp: number, sorted: readonly number[]): number {
  let lo = 0, hi = sorted.length;
  while (lo < hi) { const mid = (lo + hi) >> 1; if (sorted[mid] < xp - 5e-4) lo = mid + 1; else hi = mid; }
  let eq = lo;
  while (eq < sorted.length && Math.abs(sorted[eq] - xp) <= 5e-4) eq++;
  return (100 * (lo + (eq - lo) / 2)) / sorted.length;
}

/**
 * The shot card. opts.xpts: every FGA's xPoints in the tracked games, sorted (sample.json), for the percentile.
 */
export function shotCard(play: Play, shot: AnnShot, opts: { season: Season | null; xpts?: readonly number[] | null }): Card {
  const lines: Line[] = [];
  const tone = shot.cl ? CONTEST_COLORS[shot.cl] : undefined;
  // Every shot card has the same rows (owner, 2026-11-28): a field SkillCorner left blank reads "Not Provided" on a
  // shot rebuilt from the tracking, a dash otherwise.
  const blank = shot.est ? { v: "Not Provided", tone: MUTED } : { v: "–", tone: MUTED };
  const xp = xPointsOf(shot);
  const group = (title: string, rows: Line[]) => { if (rows.length) lines.push(head(title), ...rows); };

  // SkillCorner's shot quality (0-100) read as an expected make rate, xFG%. Their docs do not say it is a calibrated
  // make probability, so the % is their score as given, not a fitted one.
  const pctile = xp != null && opts.xpts?.length ? ordinal(Math.min(100, Math.max(1, Math.round(xPointsPercentile(xp, opts.xpts))))) : null;
  group("Shot Quality", [
    shot.sq != null ? { k: "xFG%", v: `${Math.round(shot.sq)}%` } : { k: "xFG%", ...blank },
    // What a make is worth, between the make rate and the points it is expected to bring (owner, 2026-12-03).
    { k: "Shot Value", v: shot.three ? "3" : "2" },
    xp != null ? { k: "xPoints", v: xp.toFixed(2) } : { k: "xPoints", ...blank },
    pctile ? { k: "xPoints Percentile", v: pctile } : { k: "xPoints Percentile", ...blank },
  ]);

  // A flagged spot would name the wrong season zone, so its Season row is a dash.
  const seasonLine = opts.season && !shot.conflict ? shotSeasonLine(seasonOf(opts.season, playerOf(play, shot.pid)), shot) : null;
  const where: Line[] = [
    shot.dist != null ? { k: "Distance (ft)", v: shot.dist.toFixed(1) } : { k: "Distance (ft)", ...blank },
    { k: "Angle", v: shotAngle(shot) },
    // The region without two or three, which Shot Value gives (owner, 2026-12-03): "Left Corner", "Top", "Key".
    shot.region ? { k: "Region", v: placeName(shot.region) } : { k: "Region", ...blank },
    seasonLine ?? { k: "Season", v: "–", tone: MUTED },
  ];

  const defense: Line[] = [
    shot.defId != null ? { k: "Defender", v: nameOf(play, shot.defId), tone } : { k: "Defender", ...blank },   // the closest one at the release
    shot.cl ? { k: "Contest", v: `${titleCase(shot.cl)}${shot.est ? " (Est.)" : ""}`, tone } : { k: "Contest", ...blank },
    shot.defDist != null ? { k: "Distance (ft)", v: shot.defDist.toFixed(1), tone } : { k: "Distance (ft)", ...blank },   // to that defender
    { k: "Blocked By", v: shot.blocked ? (shot.blocker != null ? nameOf(play, shot.blocker) : "Yes") : "No" },
    { k: "Shooting Foul", v: shot.fouled ? (shot.ft.length ? `FT ${shot.ft.filter(Boolean).length}/${shot.ft.length}` : "Yes") : "No" },
  ];

  const speed = shooterSpeed(play, shot);
  const space = spaceCreated(play, shot);
  const creation: Line[] = [
    shot.sc != null ? { k: "Shot Clock", v: shot.sc.toFixed(1) } : { k: "Shot Clock", ...blank },
    // SkillCorner's releaseTime: from the start of his touch to the release.
    shot.rt != null ? { k: "Touch Time (s)", v: shot.rt.toFixed(1) } : { k: "Touch Time (s)", ...blank },
    { k: "Speed at Release (ft/s)", v: fmtNum(speed, 1) },
    { k: "Space Created (ft)", v: space == null ? "–" : `${space > 0.05 ? "+" : ""}${Math.abs(space) < 0.05 ? "0.0" : space.toFixed(1)}`, tone: space == null ? MUTED : undefined },
    { k: "Created From", v: createdFrom(play, shot) },
    // No catch-and-shoot / off-the-dribble row: Dribbles and Type already say it (owner, 2026-11-29).
    shot.drb != null ? { k: "Dribbles", v: String(shot.drb) } : { k: "Dribbles", ...blank },
    shot.type ? { k: "Type", v: titleCase(words(shot.type)) } : { k: "Type", ...blank },
    ...passLines(play, shot),
  ];
  // Creation sits under Shot Quality, then Location and Defense, so the two-column card reads Shot Quality and
  // Creation on the left, Location, Defense and Rebounding on the right (owner, 2026-11-24).
  group("Creation", creation);
  group("Location", where);
  group("Defense", defense);

  // One line per rebounding role, with how many attackers took it (the shooter's own crash counts as a crash); dashes
  // where the roles were not worked out for the shot.
  const roles = (play.ann?.glass ?? []).filter((g) => g.f === shot.f);
  const n = (r: string) => roles.filter((g) => g.role === r).length;
  group("Rebounding", ([[n("crash") + n("follow"), "Crash"], [n("back"), "Retreat"], [n("safety"), "Safety"], [n("hold"), "Hold"]] as [number, string][])
    .map(([c, w]) => (roles.length ? { k: w, v: String(c), tone: c ? undefined : MUTED } : { k: w, v: "–", tone: MUTED })));
  if (shot.est) group("Data Note", [{ k: "Shot Context", v: shot.conflict ? `From Tracking, Spot ${shot.three ? "Inside" : "Beyond"} the Arc` : "From Tracking", tone: shot.conflict ? "#F5B02E" : MUTED }]);
  return { title: madeOf(shot), who: nameOf(play, shot.pid), tone: shot.made ? "#2FAE5A" : "#E04848", flag: shot.blocked ? "Blocked" : undefined, lines };
}

// ---- drives and closeouts --------------------------------------------------------------------------

// A number alone (its unit is in the row's label, so values line up), or a dash when missing.
const fmtNum = (v: number | null | undefined, digits: number): string =>
  v == null || Number.isNaN(v) ? "–" : v.toFixed(digits);

/** One player's movement over an action, from the tracking (lightly smoothed; see motion.ts). The rows are not prefixed with
 * his part ("Driver Max Speed"): the card names him in its player rows above. */
function movementLines(play: Play, pid: number, f0: number, f1: number): Line[] {
  const m = stretch(play, pid, f0, f1);   // dashes when he is not tracked over the action (every card keeps its rows)
  return [
    { k: "Duration (s)", v: m ? m.secs.toFixed(1) : ((f1 - f0) / 25).toFixed(1) },
    { k: "Max Speed (ft/s)", v: fmtNum(m?.maxSpeed, 1) },
    { k: "Dist Covered (ft)", v: fmtNum(m?.dist, 1) },
    { k: "Max Accel (ft/s²)", v: fmtNum(m?.accel, 1) },
    { k: "Max Decel (ft/s²)", v: fmtNum(m?.decel, 1) },
  ];
}

/** Lines under a subheader, or nothing when there are no lines (as the shot card's groups). */
const grouped = (title: string, rows: Line[]): Line[] => (rows.length ? [head(title), ...rows] : []);

/** The gap between two players at an action's start and end, as two rows (tracking; dashes where either is missing). */
function gapLines(play: Play, a: number, b: number | undefined | null, f0: number, f1: number): Line[] {
  return [
    { k: "Starting Gap (ft)", v: b == null ? "–" : fmtNum(gapAt(play, a, b, f0), 1) },
    { k: "Ending Gap (ft)", v: b == null ? "–" : fmtNum(gapAt(play, a, b, f1), 1) },
  ];
}

/** How a drive was created (SkillCorner's category), in words. */
const DRIVE_CATEGORY: Record<string, string> = {
  pick: "Pick", handoff: "Handoff", offBallScreen: "Off-ball Screen", iso: "Isolation", closeout: "Closeout",
  miscellaneous: "Other",
};

/** A drive, grouped. Drive: how it was created, where it went and how it ended. Defense: his defender, the blow-by and
 * the gap to his defender at the start and end. Movement: how he ran (tracking). */
export function driveLines(play: Play, d: AnnDrive): Line[] {
  const drive: Line[] = [
    { k: "Created From", v: d.cat ? DRIVE_CATEGORY[d.cat] ?? titleCase(words(d.cat)) : "–" },
    { k: "Direction", v: d.dir ? titleCase(d.dir) : "–" },
    { k: "Drive Length (ft)", v: fmtNum(Math.hypot(d.x1 - d.x0, d.y1 - d.y0), 1) },
    { k: "Outcome", v: d.end ? (d.end === "shotNearBasket" ? "Shot" : titleCase(words(d.end))) : "–" },
  ];
  const defense: Line[] = [
    { k: "Defender", v: d.def != null ? nameOf(play, d.def) : "–" },
    { k: "Blow-By", v: d.blowby ? "Yes" : "No" },
    ...gapLines(play, d.pid, d.def, d.f, d.f1),
  ];
  return [...grouped("Drive", drive), ...grouped("Movement", movementLines(play, d.pid, d.f, d.f1)), ...grouped("Defense", defense)];
}

const CUT_TYPES: Record<AnnCut["kind"], string> = {
  basket: "Basket Cut", in: "Off-ball Screen", out: "Off-ball Screen", roll: "Pick and Roll", pop: "Pick and Pop", slip: "Slip Screen",
};

/** In: the cutter ended closer to the basket than he started; Out: further from it (tracking). Where he is not tracked
 * at both ends, the cut's kind decides (a basket cut, curl, roll or slip is In, a pin-down, flare or pop Out). */
function cutDirection(play: Play, c: AnnCut): "In" | "Out" {
  const a = spotAt(play, c.pid, c.f), b = spotAt(play, c.pid, c.f1);
  if (a && b) return Math.hypot(HOOP_X - b.x, b.y) < Math.hypot(HOOP_X - a.x, a.y) ? "In" : "Out";
  return c.kind === "pop" || c.kind === "out" ? "Out" : "In";
}

/** Whether a defender boxed the attacker out on the shot released at frame `shotF` (glass.R): "By #12 Maledon", "No",
 * or a dash when it was not worked out for him. */
function boxedOutText(play: Play, pid: number, shotF: number | undefined): string {
  const g = shotF == null ? undefined : (play.ann?.glass ?? []).find((x) => x.f === shotF && x.pid === pid);
  if (g?.boxed == null) return "–";
  return g.boxed ? (g.boxer != null ? `By ${nameOf(play, g.boxer)}` : "Yes") : "No";
}

/** A cut, roll, pop or slip, the same rows for every one (owner, 2026-11-28; rolls and slips 2026-12-03): first its type, direction and whether he got the ball (a crash
 * adds whether he was boxed out). Defense: his defender, the coverage on a screen (None without one) and the gap to his
 * defender at the start and end. Movement: how he ran. His defender is his matchup when the cut starts. */
export function cutLines(play: Play, c: AnnCut, pending = false): Line[] {
  const m = play.ann?.matchups.find((x) => x.off === c.pid && x.f <= c.f && x.f1 >= c.f);
  const catchAt = play.touches.find((t) => t.pid === c.pid && t.f0 >= c.f && t.f0 <= c.f1 + 12);
  const cut: Line[] = [
    { k: "Type", v: CUT_TYPES[c.kind] },
    { k: "Direction", v: cutDirection(play, c) },
    { k: "Got the Ball", v: catchAt ? "Yes" : "No" },
    { k: "Time to Catch (s)", v: catchAt ? ((catchAt.f0 - c.f) / 25).toFixed(1) : "–" },
  ];
  if (c.crash != null) cut.push({ k: "Boxed Out", v: boxedOutText(play, c.pid, c.crash) });
  const defense: Line[] = [
    { k: "Defender", v: m ? nameOf(play, m.def) : "–" },
    // "TBD" for a roll, pop or slip ahead of playback, like its pick's card (coverageView recordedPending).
    { k: "Coverage", v: pending ? "TBD" : c.cov && c.cov !== "none" ? titleCase(COVERAGE[c.cov] ?? c.cov) : "None" },
    ...gapLines(play, c.pid, m?.def, c.f, c.f1),
  ];
  // The first rows sit under the title, without a subheader of their own.
  return [...cut, ...grouped("Movement", movementLines(play, c.pid, c.f, c.f1)), ...grouped("Defense", defense)];
}

/** A closeout, grouped. Closeout: the gap the defender closed (event fields) and what the ball handler did after the
 * catch. Movement: how the defender ran out. */
export function closeoutLines(play: Play, c: AnnCloseout): Line[] {
  const closeout: Line[] = [
    { k: "Starting Gap (ft)", v: c.d0.toFixed(1) },
    { k: "Ending Gap (ft)", v: c.d1.toFixed(1) },
    { k: "After the Catch", v: c.act ? c.act.charAt(0).toUpperCase() + c.act.slice(1) : "–" },
  ];
  return [...grouped("Closeout", closeout), ...grouped("Defender Movement", movementLines(play, c.def, c.f, c.f1))];
}

/** The two attackers in a screen, by their parts: the one using it, then the screener (setter). */
const SCREEN_PARTS: Record<AnnScreen["kind"], [string, string]> = {
  pick: ["Ballhandler", "Screener"], handoff: ["Receiver", "Setter"], off_ball_screen: ["Cutter", "Screener"],
};
/** A screen's court region, as the shot card names regions but without two or three: "Right Wing", "Left Corner",
 * "Middle", "Key", "Restricted Area" (owner, 2026-11-28). */
export function screenRegion(x: number, y: number): string {
  if (Number.isNaN(x) || Number.isNaN(y)) return "–";
  return placeName(courtRegion(x, y));
}

/** A pick, handoff or off-ball screen. First, under the title: its type, the two attackers and its region. Coverage:
 * for each attacker, his defender (his matchup as the screen is set; "Receiver Defender") and, on the next row, the
 * coverage that defender played ("Receiver Coverage"), when coverage is shown ("TBD" while `pending`, a pick ahead of
 * playback). */
export function screenLines(play: Play, s: AnnScreen, coverage: boolean, pending = false): Line[] {
  const defOf = (off: number) => play.ann?.matchups.find((x) => x.off === off && x.f <= s.f && x.f1 >= s.f)?.def;
  // The same rows on every card of a kind (owner, 2026-11-28): a defender not found reads "–", no coverage called "None".
  const [usePart, scrPart] = SCREEN_PARTS[s.kind];
  const cov: Line[] = [];
  if (coverage) {
    for (const [part, off, c] of [[usePart, s.use, s.covUse], [scrPart, s.scr, s.covScr]] as [string, number, string | undefined][]) {
      const def = defOf(off);
      cov.push({ k: `${part} Defender`, v: def != null ? nameOf(play, def) : "–" });
      cov.push({ k: `${part} Coverage`, v: pending ? "TBD" : c && c !== "none" ? titleCase(COVERAGE[c] ?? c) : "None" });
    }
  }
  // Under the title, without a subheader: a screen's type (on or off the ball), the player using it (the ball handler,
  // cutter or receiver) above the screener or setter, and the court region of the screener's spot (the shot card's
  // regions without two or three: "Right Wing").
  const top: Line[] = [
    ...(s.kind === "handoff" ? [] : [{ k: "Type", v: s.kind === "pick" ? "On-ball" : "Off-ball" }]),
    { k: usePart, v: nameOf(play, s.use) },
    { k: scrPart, v: nameOf(play, s.scr) },
    { k: "Region", v: screenRegion(s.x, s.y) },
  ];
  return [...top, ...grouped("Coverage", cov)];
}

// ---- rebounds --------------------------------------------------------------------------------------

/** An attacker's rebounding role while the shot was in the air (web/scripts/glass.R), as the shot card names it. */
const GLASS_ROLE: Record<string, string> = {
  crash: "Crash", back: "Retreat", safety: "Safety", hold: "Hold", follow: "Followed His Shot", shooter: "Shooter",
};

/** A player's tracked spot at frame f (within 2 frames), in the play's frame (offense attacking +x), or null. */
function spotAt(play: Play, pid: number, f: number): { x: number; y: number } | null {
  const p = playerOf(play, pid);
  const i = frameIndex(play, f);
  if (!p || Math.abs(play.frames[i] - f) > 2 || Number.isNaN(p.x[i])) return null;
  return { x: p.x[i], y: p.y[i] };
}

/** A rebound: the shooter of the miss, then grouped. Rebound: offensive or defensive (or a team rebound), the miss and how long after
 * the release. Location: where the rebounder was when he got it (court region, distance to the basket the offense
 * attacks, from the tracking). Glass: for an offensive rebounder, his role while the shot was in the air and whether a
 * defender boxed him out; for a defensive rebounder, the attackers he boxed out. The shot it came from is the last one
 * released before it. */
export function reboundLines(play: Play, r: AnnRebound): Line[] {
  const shot = lastShot(play, r.f);
  // The same rows on every rebound card (owner, 2026-11-28), dashes where the tracking or the roles are missing.
  const reb: Line[] = [
    { k: "Type", v: r.team ? `Team, ${r.def ? "Defensive" : "Offensive"}` : r.def ? "Defensive" : "Offensive" },
    { k: "Off", v: shot ? madeOf(shot).replace("Made", "Missed") : "–" },
    { k: "After Release (s)", v: shot ? ((r.f - shot.f) / 25).toFixed(1) : "–" },
  ];
  const spot = r.pid != null ? spotAt(play, r.pid, r.f) : null;
  const from = shot ? spotAt(play, shot.pid, shot.f) : null;   // the shooter at his release, tracked
  const where: Line[] = [
    { k: "Region", v: spot ? regionName(courtRegion(spot.x, spot.y)) : "–" },
    { k: "To Basket (ft)", v: spot ? Math.hypot(HOOP_X - spot.x, spot.y).toFixed(1) : "–" },
    { k: "From Shot Spot (ft)", v: spot && from ? Math.hypot(from.x - spot.x, from.y - spot.y).toFixed(1) : "–" },
  ];
  // On the Glass: the rebounder's role while the shot was in the air (an attacker's from glass.R; "Defense" for a
  // defender), and Boxed Out: who boxed out an attacker, or the attackers a defender boxed out.
  const roles = shot ? (play.ann?.glass ?? []).filter((g) => g.f === shot.f) : [];
  const own = roles.find((g) => g.pid === r.pid);
  const glass: Line[] = [{ k: "Role", v: own ? GLASS_ROLE[own.role] ?? titleCase(own.role) : r.def && r.pid != null ? "Defense" : "–" }];
  if (own) {
    glass.push({ k: "Boxed Out", v: boxedOutText(play, own.pid, own.f) });
  } else if (r.def && r.pid != null && roles.length) {
    const boxed = roles.filter((g) => g.boxed && g.boxer === r.pid);
    glass.push({ k: "Boxed Out", v: boxed.length ? boxed.map((g) => nameOf(play, g.pid)).join(", ") : "No One", wrap: boxed.length > 1 });
  } else {
    glass.push({ k: "Boxed Out", v: "–" });
  }
  glass.push({ k: "Attackers Crashing", v: roles.length ? String(roles.filter((g) => g.role === "crash" || g.role === "follow").length) : "–" });
  // The shooter first, outside the groups: the hover card shows him with the players (ActionCard.svelte, PLAYER_KEYS).
  const shooter: Line[] = shot ? [{ k: "Shooter", v: nameOf(play, shot.pid) }] : [];
  return [...shooter, ...grouped("Rebound", reb), ...grouped("Location", where), ...grouped("On the Glass", glass)];
}

// ---- possession card -----------------------------------------------------------------------------

/** The possession's own chances, in order (a play's window can reach into the neighbouring possessions'). */
export const ownChances = (play: Play): AnnChance[] =>
  (play.ann?.chances ?? []).filter((c) => c.poss === play.id).sort((a, b) => a.f - b.f);

/** The chance under way at frame `f`, if any. */
export function chanceAt(play: Play, f: number): AnnChance | null {
  let out: AnnChance | null = null;
  for (const c of ownChances(play)) if (c.f <= f) out = c;
  return out;
}

export function possessionCard(play: Play, f: number, gc: number): Card {
  const ann = play.ann;
  const own = ownChances(play);
  const start = own[0]?.f ?? play.frames[0];
  const live = <T extends { f: number }>(rows: T[] | undefined) => (rows ?? []).filter((r) => r.f >= start && r.f <= f);
  const lines: Line[] = [];
  if (play.startType) lines.push({ k: "Start", v: START_LABELS[play.startType] ?? play.startType, wrap: true });
  const now = own.filter((c) => c.f <= f);
  if (own.length) {
    const orb = live(ann?.rebounds).filter((r) => !r.def && !r.team).length;
    lines.push({ k: "Chance", v: `${Math.max(1, now.length)} of ${own.length}${orb ? ` · ${orb} Off. Reb.` : ""}${now.some((c) => c.transition) ? " · Transition" : ""}` });
  }
  // Touches under way at any point since the chance began (the first can start a moment before it, on the inbound).
  const touches = play.touches.filter((t) => t.f1 >= start && t.f0 <= f);
  const dribbles = (ann?.dribbles ?? []).filter((d) => d.f >= Math.min(start, touches[0]?.f0 ?? start) && d.f <= f);
  lines.push({ k: "Touches", v: String(touches.length) });
  lines.push({ k: "Passes", v: String(live(ann?.passes).length) });
  // The current ball handler: the latest touch to have started (while a pass is in the air, the passer's touch).
  // Dribbles and Ball are his alone: dribbles on this touch so far, and how long he has held it.
  const cur = touches.reduce<(typeof touches)[number] | null>((a, t) => (!a || t.f0 >= a.f0 ? t : a), null);
  if (cur) {
    lines.push({ k: "Dribbles", v: String(dribbles.filter((d) => d.pid === cur.pid && d.f >= cur.f0 && d.f <= Math.min(f, cur.f1)).length) });
    lines.push({ k: "Ball", v: nameOf(play, cur.pid) });
    lines.push({ k: "Held (s)", v: ((Math.min(f, cur.f1) - cur.f0) / 25).toFixed(1) });
  } else {
    lines.push({ k: "Dribbles", v: "0" });
  }
  // Every free throw carries its foul, so the fouls' lists hold them all once (a shot's list repeats its foul's).
  const ft = live(ann?.fouls).flatMap((x) => x.ft);
  if (ft.length) lines.push({ k: "Free Throws", v: `${ft.filter(Boolean).length}/${ft.length}` });
  return { title: "Possession", lines };
}

/** Minutes each player had played entering the chance under way at frame `f`. */
export function minutesAt(play: Play, f: number): Map<number, number> {
  const c = chanceAt(play, f) ?? ownChances(play)[0];
  return new Map((c?.mins ?? []).map((m) => [m.pid, m.min]));
}
