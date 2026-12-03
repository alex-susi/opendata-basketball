<script lang="ts">
  // The hover card for one or more actions on a timeline (the trace panel's, or the narrow strip shown when the
  // trace panel is off). Actions within a few pixels of each other share the card, a section each, side by side with
  // their titles level (owner, 2026-11-24; a section may be taller than its neighbour). Fixed to the
  // window, so a scrolling panel never clips it; a card with details opens upward, over the court. Each section opens
  // with the action alone in bold ("Pick") and its time just after it; an action about one attacker (a shot, drive,
  // cut, post-up or isolation) names him in bold at the line's right end. Then one row per other player, named by his
  // part in it (Screener, Ballhandler, Defender…), then the action's details in groups, each under a subheader
  // (lib/context.ts). Every card of one action type has the same rows.
  //   x     the pointer's tick line, window px (the card centres on it, kept inside the window)
  //   y     the top of the timeline, window px
  import { toPage } from "../lib/fit.svelte";
  import { closeoutLines, cutLines, driveLines, nameOf, reboundLines, screenLines, shotCard, titleCase, type Line } from "../lib/context";
  import { clamp } from "../lib/geometry";
  import { foulLines, turnoverLines } from "../lib/whistles";
  import { passAt, passCardLines, passRoles } from "../lib/passes";
  import { paintAt, paintCardLines } from "../lib/paint";
  import { pickOfRun } from "../lib/cuts";
  import { recordedPending } from "../lib/coverageView.svelte";
  import { FPS, type Tick } from "../lib/sequence";
  import type { Play } from "../lib/types";
  import { season, viewer } from "../lib/viewer.svelte";

  let { play, ticks, x, y, up = false }: { play: Play; ticks: Tick[]; x: number; y: number; up?: boolean } = $props();

  // The players in an action, each named by his part in it. Where the action has no annotation row to name them
  // from (a free throw, say), the player as the label gives him.
  const role = (k: string, pid: number | undefined): Line[] => (pid == null ? [] : [{ k, v: nameOf(play, pid) }]);
  const SCREEN_ROLES = new Set(["pick", "handoff", "off_ball_screen"]);
  // Rows the detail lines already carry for a foul, a turnover or a rebound (its shooter): shown with the players
  // instead, above the card's subheaders. A drive's or cut's defender stays in its Defense group.
  const PLAYER_KEYS = new Set(["Fouler", "Fouled", "Lost By", "Stolen By", "Shooter"]);
  // An action about one attacker alone (a shot, a drive, a cut, a post-up or an isolation) names him at the right end of
  // the title line instead of on a row of his own (owner, 2026-11-28).
  function whoFor(tick: Tick): string | null {
    const ev = tick.event, ann = play.ann;
    if (!ann) return null;
    const pid = ev.kind === "made" || ev.kind === "missed" ? ann.shots.find((r) => r.f === ev.f)?.pid
      : ev.kind === "drive" ? ann.drives.find((r) => r.f === ev.f)?.pid
      : ev.kind === "cut" ? ann.cuts?.find((r) => r.f === ev.f && play.players.find((p) => p.id === r.pid)?.last === ev.who)?.pid
      : ev.kind === "post" || ev.kind === "isolation" ? ann.solos?.find((r) => r.f === ev.f && r.kind === ev.kind)?.pid
      : ev.kind === "paint" ? paintAt(play, ev.f, ev.who)?.pid
      : undefined;
    return pid == null ? null : nameOf(play, pid);
  }
  function rolesFor(tick: Tick): Line[] {
    const ev = tick.event, ann = play.ann;
    const fallback = (): Line[] => {
      const rest = ev.label.split(": ").slice(1).join(": ").replace(/ ([^)]*)$/, "");
      return rest ? [{ k: "Player", v: rest }] : [];
    };
    if (!ann) return fallback();
    if (SCREEN_ROLES.has(ev.kind)) {   // a screen's players are in its lines, under its Type (screenLines)
      return ann.screens.some((r) => r.f === ev.f && r.kind === ev.kind) ? [] : fallback();
    }
    if (whoFor(tick) != null) {   // the attacker is on the title line; a post-up's or isolation's defender keeps his row
      const solo = ev.kind === "post" || ev.kind === "isolation" ? ann.solos?.find((r) => r.f === ev.f && r.kind === ev.kind) : undefined;
      return solo ? [{ k: "Defender", v: solo.def != null ? nameOf(play, solo.def) : "–" }] : [];
    }
    if (ev.kind === "made" || ev.kind === "missed" || ev.kind === "drive" || ev.kind === "cut") return fallback();
    if (ev.kind === "closeout") {
      const c = ann.closeouts.find((r) => r.f === ev.f);
      return c ? [...role("Defender", c.def), ...role("Ballhandler", c.pid)] : fallback();
    }
    if (ev.kind === "pass") {
      const p = passAt(play, ev.f);
      return p ? passRoles(play, p) : fallback();
    }
    if (ev.kind === "post" || ev.kind === "isolation") return fallback();
    if (ev.kind === "rebound") {
      const r = ann.rebounds.find((x) => x.f === ev.f);
      return r?.pid != null ? role("Rebounder", r.pid) : fallback();
    }
    if (ev.kind === "foul" || ev.kind === "turnover") return [];   // from the detail lines (PLAYER_KEYS)
    return fallback();
  }

  // More about a hovered action: lines from the annotations that are switched on. (The points-per-action tables of
  // lib/player.ts, actionTable, were taken off the card 2026-11-16 to keep it narrow.)
  function linesFor(tick: Tick): { lines: Line[] } {
    const ev = tick.event, ann = play.ann, none = { lines: [] };
    if (!ann) return none;
    // The shot card shows here on hover, the only place it appears (the card over the court was removed 2026-11-19).
    if (ev.kind === "made" || ev.kind === "missed") {
      const shot = ann.shots.find((s) => s.f === ev.f);
      return shot ? { lines: shotCard(play, shot, { peak: viewer.ann.tracking, season: season.data, xpts: season.sample?.league.xpts }).lines } : none;
    }
    if (ev.kind === "drive") {
      const d = ann.drives.find((r) => r.f === ev.f);
      return d ? { lines: driveLines(play, d) } : none;
    }
    if (ev.kind === "closeout") {
      const c = ann.closeouts.find((r) => r.f === ev.f);
      return c ? { lines: closeoutLines(play, c) } : none;
    }
    if (ev.kind === "pass") {
      const p = passAt(play, ev.f);
      return p ? { lines: passCardLines(play, p) } : none;
    }
    if (ev.kind === "foul") {
      const fo = ann.fouls.find((r) => r.f === ev.f);
      return fo ? { lines: foulLines(play, fo) } : none;
    }
    if (ev.kind === "turnover") {
      const t = ann.turnovers.find((r) => r.f === ev.f);
      return t ? { lines: turnoverLines(play, t) } : none;
    }
    if (ev.kind === "cut") {
      const c = ann.cuts?.find((r) => r.f === ev.f && play.players.find((p) => p.id === r.pid)?.last === ev.who);
      const pick = c ? pickOfRun(play, c) : undefined;
      return c ? { lines: cutLines(play, c, !!pick && recordedPending(play, pick)) } : none;
    }
    if (ev.kind === "post" || ev.kind === "isolation") {
      return none;
    }
    if (ev.kind === "paint") {
      const pt = paintAt(play, ev.f, ev.who);
      return pt ? { lines: paintCardLines(play, pt) } : none;
    }
    if (ev.kind === "rebound") {
      const r = ann.rebounds.find((x) => x.f === ev.f);
      return r ? { lines: reboundLines(play, r) } : none;
    }
    const screen = ann.screens.find((r) => r.f === ev.f && r.kind === ev.kind);
    // Coverage shows here whether or not Defensive Context (the court drawing's toggle) is on, once the screen's recorded
    // coverage may be seen (Predict mode hides a pick's until it is revealed, lib/coverageView.svelte.ts). A pick ahead of
    // playback reads "TBD", like the Coverage Prediction card, until its pick frame (leakage audit, 2026-11-28).
    return screen ? { lines: screenLines(play, screen, true, recordedPending(play, screen)) } : none;
  }
  // A tall card (more than three groups and at least TALL rows) puts its groups in two columns, so it is shorter and
  // wider. Cards with three groups or fewer (drives, cuts, closeouts) stay one column (owner, 2026-11-24).
  // The groups keep their order (the left column's top to bottom, then the right's), split where the two columns come
  // closest in height. Both columns start and end level: the spare height goes between a column's groups, or between
  // the rows of a column that holds one group (app.css, .tc-cols).
  const TALL = 12;
  interface Group { head: Line | null; rows: Line[] }
  function groupsOf(lines: Line[]): Group[] {
    const out: Group[] = [];
    for (const l of lines) {
      if (l.head) out.push({ head: l, rows: [] });
      else if (out.length) out[out.length - 1].rows.push(l);
      else out.push({ head: null, rows: [l] });
    }
    return out;
  }
  // A group's height in rows: a subheader is about 1.5 rows with its margins.
  const height = (gs: Group[]) => gs.reduce((s, g) => s + g.rows.length + (g.head ? 1.5 : 0), 0);
  function columns(lines: Line[], extra: number): { top: Group[]; cols: Group[][] | null } {
    const all = groupsOf(lines);
    const top = all.length && !all[0].head ? [all[0]] : [];   // rows before the first subheader stay full width
    const gs = all.slice(top.length);
    if (gs.length <= 3 || height(all) + extra < TALL) return { top, cols: null };
    let best = 1;
    for (let k = 2; k < gs.length; k++) {
      if (Math.abs(height(gs.slice(0, k)) - height(gs.slice(k))) < Math.abs(height(gs.slice(0, best)) - height(gs.slice(best)))) best = k;
    }
    return { top, cols: [gs.slice(0, best), gs.slice(best)] };
  }
  const cards = $derived(ticks.map((tick) => {
    const { lines } = linesFor(tick);
    const moved = lines.filter((l) => !l.head && PLAYER_KEYS.has(l.k));
    const roles = [...rolesFor(tick), ...moved];
    const rest = lines.filter((l) => !moved.includes(l));
    return { tick, who: whoFor(tick), roles, lines: rest, ...columns(rest, roles.length + 1) };
  }));
  const rises = $derived(up || cards.length > 1 || cards.some((c) => c.lines.length > 0 || c.roles.length > 0));
  // The action alone: the label before its players ("Made 2", "Shooting Foul"), without a shot type. Picks and
  // off-ball screens are both "Screen" (their Type row says which, owner 2026-11-28).
  const title = (tick: Tick) => tick.event.kind === "pick" || tick.event.kind === "off_ball_screen" ? "Screen"
    : titleCase(tick.event.label.split(": ")[0].replace(/ \([^)]*\)$/, ""));
  let w = $state(260);
</script>

{#if cards.length}
  <div class="trace-card" class:up={rises} bind:clientWidth={w}
       style:left="{clamp(x - w / 2, 4, Math.max(4, toPage(window.innerWidth) - w - 4))}px" style:top="{y + 6}px">
    {#each cards as card, n (n)}
      <div class="tc-card">
      <!-- The time on a tab over the section's top-left corner, like a file folder's label. -->
      <span class="tc-tab">{(card.tick.k / FPS).toFixed(1)} s</span>
      <span class="trace-card-head"><b class={card.tick.event.kind}>{title(card.tick)}{#if card.tick.event.flag}<i class="event-flag">{card.tick.event.flag === "BLK" ? "Blocked" : "Steal"}</i>{/if}</b>{#if card.who}<b class="trace-card-who">{card.who}</b>{/if}</span>
      {#each card.roles as line}<span class="card-line"><span>{line.k}</span><span>{line.v}</span></span>{/each}
      {#if card.cols}
        {#each card.top as g}{@render group(g)}{/each}
        <div class="tc-cols">
          {#each card.cols as col, c (c)}
            <div class="tc-col" class:one={col.length === 1}>{#each col as g}<div class="tc-group">{#if g.head}{@render row(g.head)}{/if}<div class="tc-rows">{#each g.rows as line}{@render row(line)}{/each}</div></div>{/each}</div>
          {/each}
        </div>
      {:else}
        {#each card.lines as line}{@render row(line)}{/each}
      {/if}
      </div>
    {/each}
  </div>
{/if}

{#snippet group(g: Group)}
  {#if g.head}{@render row(g.head)}{/if}
  {#each g.rows as line}{@render row(line)}{/each}
{/snippet}

{#snippet row(line: Line)}
  {#if line.head}<span class="card-head">{line.k}</span>{:else}<span class="card-line"><span>{line.k}</span><span style:color={line.tone}>{line.v}</span></span>{/if}
{/snippet}
