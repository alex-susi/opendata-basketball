// Team colours as the viewer draws them. A play's kits come with its export (team_kit and side_colors in
// play_viewer/01_app/R/data.R): the away team wears its secondary colour when the two primaries are alike. A player's
// dot is his team's primary alone, numbered in white (dark on a light primary). The secondary colour marks a
// player: the glow round the ball handler, and the ring round a selected player and his nearest opponent.

const WHITE = "#FFFFFF";
const DARK = "#0B0E14";

function rgb(hex: string): [number, number, number] {
  const h = hex.replace("#", "");
  const n = parseInt(h.length === 3 ? h.replace(/./g, (c) => c + c) : h, 16);
  return [(n >> 16) & 255, (n >> 8) & 255, n & 255];
}

function luminance(hex: string): number {
  const v = rgb(hex).map((c) => c / 255).map((c) => (c <= 0.03928 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4));
  return 0.2126 * v[0] + 0.7152 * v[1] + 0.0722 * v[2];
}

/** WCAG contrast ratio between two colours, from 1 to 21. */
export function contrast(a: string, b: string): number {
  const [lo, hi] = [luminance(a), luminance(b)].sort((x, y) => x - y);
  return (hi + 0.05) / (lo + 0.05);
}

/** The number on a dot of this colour: white, unless the colour is too light for white to read (yellow, sky blue). */
export function dotInk(fill: string): string {
  return contrast(WHITE, fill) >= 2.9 ? WHITE : DARK;
}

/** The colour as it is, or darkened toward black in small steps until it has at least `min` contrast with `bg`. */
export function readableOn(hex: string, bg: string, min: number): string {
  const [r, g, b] = rgb(hex);
  for (let k = 0; k <= 10; k++) {
    const f = 1 - k * 0.08;
    const out = `#${[r, g, b].map((c) => Math.round(c * f).toString(16).padStart(2, "0")).join("")}`;
    if (contrast(out, bg) >= min) return out;
  }
  return DARK;
}

/** A colour mixed toward `to` by share `t` (0 to 1), as hex. */
function mixHex(hex: string, to: [number, number, number], t: number): string {
  return `#${rgb(hex).map((c, i) => Math.round(c + (to[i] - c) * t).toString(16).padStart(2, "0")).join("")}`;
}

/** A scorebug team box's fill and text for the theme (owner, 2026-12-03). By day the club colour is mixed toward white
 * (at least 60%) with black text, so the box reads pale; at night toward black (at least 30%) with white text. Either
 * way it keeps mixing in steps until the text has at least BUG_CONTRAST against it. */
const BUG_MIX = { day: 0.6, night: 0.3 }, BUG_CONTRAST = 6;
export function bugColors(fill: string, light: boolean): { fill: string; ink: string } {
  const ink = light ? DARK : WHITE;
  const to: [number, number, number] = light ? [255, 255, 255] : [0, 0, 0];
  for (let t = light ? BUG_MIX.day : BUG_MIX.night; t < 1; t += 0.05) {
    const out = mixHex(fill, to, t);
    if (contrast(out, ink) >= BUG_CONTRAST) return { fill: out, ink };
  }
  return { fill: mixHex(fill, to, 0.95), ink };
}

/** A hex colour with an opacity, as rgba(). */
export function withAlpha(hex: string, alpha: number): string {
  return `rgba(${rgb(hex).join(",")},${alpha})`;
}
