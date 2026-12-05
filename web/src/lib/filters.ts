// The sidebar filters. Pure, so the parity test can run it in Node against the Shiny server's results.

import type { PlayRow } from "./types";

export interface FilterState {
  game: string[];
  period: string[];
  result: string[];
  shotType: string[];
  types: string[];
  typesMode: "any" | "all";
  team: string[];
  teamSide: "any" | "off" | "def";
  player: string;
  playerRole: "any" | "off" | "def" | "actor";
  /** Offensive rebounds in the possession: "with" at least one, "without" none. */
  oreb: "any" | "with" | "without";
}

/** The Action filter's "Offensive Rebound" choice: not a play type in the data but the possession's oreb count, so it
 * matches plays where a player collected at least one (combined with the other actions by Any / All like them). */
export const OREB_ACTION = "oreb";

/** The Result filter's two foul choices, in place of the export's "Foul" (owner, 2026-11-30): a foul on a shot (an
 * and-one included) and a foul not on a shot. */
export const SHOOTING_FOUL = "Shooting Foul", NON_SHOOTING_FOUL = "Non-Shooting Foul";
const resultIs = (p: PlayRow, r: string): boolean =>
  r === SHOOTING_FOUL ? p.foul === "shooting"
  : r === NON_SHOOTING_FOUL ? p.result === "Foul" && p.foul !== "shooting" && !p.and1
  : p.result === r;

export function emptyFilters(): FilterState {
  return { game: [], period: [], result: [], shotType: [], types: [], typesMode: "any", team: [], teamSide: "any",
           player: "", playerRole: "any", oreb: "any" };
}

// R: filter_plays() in play_viewer/01_app/R/data.R. Checks run in the same order; an empty selection means
// "no restriction", exactly as length(f[["..."]]) == 0 does there.
export function filterPlays(plays: PlayRow[], f: FilterState): PlayRow[] {
  const games = f.game.map(Number), periods = f.period.map(Number), teams = f.team.map(Number);
  const player = f.player === "" ? null : Number(f.player);
  return plays.filter((p) => {
    if (games.length && !games.includes(p.gameId)) return false;
    if (periods.length && !periods.includes(p.q)) return false;
    if (f.result.length && !f.result.some((r) => resultIs(p, r))) return false;
    if (f.shotType.length && !p.shotTypes.some((s) => f.shotType.includes(s))) return false;
    if (f.oreb === "with" && !(p.oreb > 0)) return false;
    if (f.oreb === "without" && p.oreb > 0) return false;
    if (f.types.length) {
      const has = (t: string) => (t === OREB_ACTION ? p.oreb > 0 : p.types.includes(t));
      const ok = f.typesMode === "all" ? f.types.every(has) : f.types.some(has);
      if (!ok) return false;
    }
    if (teams.length) {
      const onOff = teams.includes(p.offTeam), onDef = teams.includes(p.defTeam);
      if (!(f.teamSide === "off" ? onOff : f.teamSide === "def" ? onDef : onOff || onDef)) return false;
    }
    if (player !== null) {
      const onOff = p.offIds.includes(player), onDef = p.defIds.includes(player);
      // "In the action": named in an action event of a selected play type, or of any type (shots included) when none is
      // selected. A pass counts only when Pass is selected, since nearly every attacker passes in nearly every play.
      const acting = f.types.filter((t) => t !== OREB_ACTION);
      const acted = p.actors.some(([type, pid]) => pid === player && (acting.length ? acting.includes(type) : type !== "pass"));
      const ok = f.playerRole === "off" ? onOff : f.playerRole === "def" ? onDef : f.playerRole === "actor" ? acted : onOff || onDef;
      if (!ok) return false;
    }
    return true;
  });
}
