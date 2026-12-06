<script lang="ts">
  // Screen Coverage > Scout (#/coverage-scout, coverage product plan Phase 7, 2026-11-28): find comparable ball
  // screens in the ten games and open any of them in the play viewer 2 s before the pick marker.
  //
  // Five filter groups, in the plan's order: defense and game, the screen's players and their groups, the screen's
  // context, the forecast (moment first, then a probability) and the recorded coverage. Above the list, the recorded
  // share of each coverage (with a 95% interval) sits beside the live model's average forecast at the chosen moment,
  // both counted per screen. The recorded coverage can be hidden, and then nothing on the tab reads it. Filters and
  // the selected screen live in the address (lib/scout.ts), so a link reopens the same view.
  import MultiSelect from "./MultiSelect.svelte";
  import { emptyScout, filterScout, loadScout, notRead, parseScout, PARTS, probAt, scoutQuery, tendencies,
           type ScoutFile, type ScoutFilters, type ScoutScreen } from "../lib/scout";
  import { teamAbbr } from "../lib/teams";
  import type { Option } from "../lib/types";

  let { query = "", onquery, onopen }: { query?: string; onquery: (q: string) => void; onopen: (poss: string, f0: number) => void } = $props();

  let file = $state.raw<ScoutFile | null>(null);
  let missing = $state(false);
  let q = $state<ScoutFilters>(emptyScout());
  let sel = $state<string | null>(null);
  const PAGE = 50;
  let shown = $state(PAGE);

  loadScout().then((f) => {
    if (!f) { missing = true; return; }
    const parsed = parseScout(query, f.horizons.length);
    q = parsed.filters;
    sel = parsed.sel;
    file = f;
  });

  // Every change to the filters or the selection goes back to the address.
  $effect(() => { if (file) onquery(scoutQuery(q, sel)); });

  const list = $derived(file ? filterScout(file, q) : []);
  const tend = $derived(file ? tendencies(file, list, q.horizon, q.reveal) : null);
  const outside = $derived(file ? notRead(file, q) : null);
  // A new filter starts the list from the top.
  $effect(() => { void list; shown = PAGE; });

  // ---- options ----
  const teamName = (id: number) => file?.teams.find((t) => t.id === id)?.name ?? String(id);
  const abbr = (id: number) => teamAbbr(teamName(id));
  const teamOpts = $derived<Option[]>(file ? [...file.teams].sort((a, b) => a.name.localeCompare(b.name)).map((t) => ({ value: String(t.id), label: t.name })) : []);
  const gameLabel = (id: number) => {
    const g = file?.games.find((x) => x.id === id);
    return g ? `${abbr(g.home)} ${g.home_score}-${g.away_score} ${abbr(g.away)} · ${g.date}` : String(id);
  };
  const gameOpts = $derived<Option[]>(file ? file.games.map((g) => ({ value: String(g.id), label: gameLabel(g.id) })) : []);
  // Players of one role (0 handler, 1 screener, 2 handler's defender, 3 screener's defender), with their team.
  function playerOpts(role: number): Option[] {
    if (!file) return [];
    const ids = [file.screens.map((s) => s.h), file.screens.map((s) => s.s), file.screens.map((s) => s.bd), file.screens.map((s) => s.sd)][role];
    const seen = new Map<number, string>();
    file.screens.forEach((s, i) => { if (!seen.has(ids[i])) seen.set(ids[i], `${s.names[role]} · ${abbr(role < 2 ? s.off : s.def)}`); });
    return [...seen].map(([v, label]) => ({ value: String(v), label })).sort((a, b) => a.label.localeCompare(b.label));
  }
  const opts = $derived(file ? [0, 1, 2, 3].map(playerOpts) : [[], [], [], []]);

  const LOC: Record<string, string> = { middle: "Middle", wing: "Wing", stepUp: "Step-up" };
  const GROUP: Record<string, string> = { guard: "Guard", wing: "Wing", big: "Big" };
  const cap = (s: string) => s.replace(/\b[a-z]/g, (c) => c.toUpperCase());
  const moment = (t: number) => (t === 0 ? "Pick marker" : `${Math.abs(t).toFixed(1)} s ${t < 0 ? "before" : "after"}`);
  const STOP_WORD: Record<string, string> = { "handler pass": "handler passed", "next screen": "next screen", "dead ball": "dead ball", "chance end": "chance over" };
  // A coverage outside the five, in words ("over + none" has no coverage recorded on the screener).
  const outsideWord = (c: string) => (c.endsWith(" + none") ? `${c.split(" + ")[0]} with no screener coverage recorded` : c.startsWith("none + ") ? `no handler coverage recorded (${c.split(" + ")[1]} on the screener)` : c);
  const pct = (v: number | null, d = 0) => (v == null ? "–" : `${(100 * v).toFixed(d)}%`);
  const clock = (s: number) => `${Math.floor(s / 60)}:${String(Math.floor(s % 60)).padStart(2, "0")}`;
  const quarterName = (p: number) => (p >= 5 ? "OT" : `Q${p}`);

  /** Toggle a value in one of the chip filters. */
  function flip(key: "bdGroup" | "sdGroup" | "sGroup" | "loc" | "quarter" | "recorded", v: string): void {
    q[key] = q[key].includes(v) ? q[key].filter((x) => x !== v) : [...q[key], v];
  }
  const reset = () => { q = emptyScout(); sel = null; };

  /** The forecast at the chosen moment: the two leading coverages, or why there is none. */
  function readOf(s: ScoutScreen): { top: [string, number][]; why: string | null } {
    const p = s.forecast[q.horizon];
    if (!file || !p) {
      const st = file?.status_codes[s.status[q.horizon]] ?? "";
      const why = st === "after_stop" ? `Forecast ended · ${STOP_WORD[s.stop?.kind ?? ""] ?? "episode over"}`
        : st === "short_history" ? "Tracking too thin" : st === "players_missing" ? "Screen player not tracked"
        : st === "other_possession" ? "Outside the possession" : "No forecast";
      return { top: [], why };
    }
    const order = p.map((v, j) => [file!.calls[j], v / 10] as [string, number]).sort((a, b) => b[1] - a[1]);
    return { top: order.slice(0, 2), why: null };
  }
  function open(s: ScoutScreen): void {
    sel = s.id;
    onopen(s.poss, s.f0);
  }
</script>

<div class="doc-inner scout">
  <h1>Scout Ball-Screen Coverage</h1>
  <ul class="facts lede">
    <li>How does a defense guard ball screens, and how early does the model see it coming? I built this tab to find comparable ball screens in the ten tracked games and open any of them in the play viewer 2 s before the pick marker</li>
    <li>Every count is per screen. The forecast is the live model's, held out from each screen's game, read at one moment you choose. A screen is judged on that moment alone, never its best value over the play</li>
  </ul>

  {#if missing}
    <p class="sc-empty">The screen table has not been exported. Run <code>screen_coverage/01_scripts/04_site/03_export_scout.R</code>.</p>
  {:else if !file || !tend || !outside}
    <p class="sc-empty">Loading screens…</p>
  {:else}
    <!-- The five filter groups. -->
    <section class="sc-filters">
      <fieldset>
        <legend>1 · Defense and Game</legend>
        <MultiSelect label="Defense" options={teamOpts} placeholder="Any defense" bind:value={q.def} />
        <MultiSelect label="Game" options={gameOpts} placeholder="Any game" bind:value={q.game} />
      </fieldset>
      <fieldset>
        <legend>2 · Screen Players</legend>
        <MultiSelect label="Ball handler" options={opts[0]} placeholder="Any handler" bind:value={q.handler} />
        <MultiSelect label="Screener" options={opts[1]} placeholder="Any screener" bind:value={q.screener} />
        <MultiSelect label="Handler's defender" options={opts[2]} placeholder="Any defender" bind:value={q.bdef} />
        <MultiSelect label="Screener's defender" options={opts[3]} placeholder="Any defender" bind:value={q.sdef} />
        {#each [{ key: "sGroup", label: "Screener is a" }, { key: "bdGroup", label: "Handler's defender is a" }, { key: "sdGroup", label: "Screener's defender is a" }] as g (g.key)}
          {@const key = g.key as "sGroup" | "bdGroup" | "sdGroup"}
          <div class="sc-chips"><span>{g.label}</span>
            {#each file.groups as v (v)}<button type="button" class:on={q[key].includes(v)} onclick={() => flip(key, v)}>{GROUP[v]}</button>{/each}</div>
        {/each}
      </fieldset>
      <fieldset>
        <legend>3 · Screen Context</legend>
        <div class="sc-chips"><span>Location</span>
          {#each Object.keys(LOC) as v (v)}<button type="button" class:on={q.loc.includes(v)} onclick={() => flip("loc", v)}>{LOC[v]}</button>{/each}</div>
        <div class="sc-chips"><span>Quarter</span>
          {#each ["1", "2", "3", "4", "OT"] as v (v)}<button type="button" class:on={q.quarter.includes(v)} onclick={() => flip("quarter", v)}>{v === "OT" ? "OT" : `Q${v}`}</button>{/each}</div>
        <div class="sc-chips"><span>Chance</span>
          {#each [["", "Any"], ["half", "Half court"], ["transition", "Transition"]] as [v, label] (v)}
            <button type="button" class:on={q.transition === v} onclick={() => { q.transition = v as ScoutFilters["transition"]; }}>{label}</button>{/each}</div>
      </fieldset>
      <fieldset>
        <legend>4 · Forecast</legend>
        <div class="sc-chips"><span>Moment</span>
          {#each file.horizons as t, i (i)}<button type="button" class:on={q.horizon === i} onclick={() => { q.horizon = i; }}>{moment(t)}</button>{/each}</div>
        <label class="sc-row"><span>P(Coverage) at that moment</span>
          <select bind:value={q.probOf}>
            <option value="">Any forecast</option>
            {#each file.calls as c (c)}<option value={c}>{cap(c)}</option>{/each}
            {#each PARTS as c (c)}<option value={c}>{cap(c)} (one defender)</option>{/each}
          </select>
        </label>
        {#if q.probOf}
          <label class="sc-row"><span>At least {q.probMin}%</span><input type="range" min="0" max="100" step="5" bind:value={q.probMin} /></label>
        {/if}
      </fieldset>
      <fieldset>
        <legend>5 · Recorded Coverage</legend>
        <label class="sc-row"><input type="checkbox" bind:checked={q.reveal} /><span>Show SkillCorner's recorded coverage</span></label>
        {#if q.reveal}
          <div class="sc-chips">
            {#each file.calls as c (c)}<button type="button" class:on={q.recorded.includes(c)} onclick={() => flip("recorded", c)}>{cap(c)}</button>{/each}</div>
        {:else}
          <p class="sc-note">Hidden · no filter, column or share reads it, so you can guess first and check later</p>
        {/if}
      </fieldset>
      <div class="sc-reset"><button type="button" class="link" onclick={reset}>Reset all filters</button></div>
    </section>

    <!-- Tendencies of the screens that pass. -->
    <section>
      <h2>Tendencies</h2>
      <p class="sc-note">{tend.screens.toLocaleString("en-US")} screens in {tend.games} {tend.games === 1 ? "game" : "games"} · the forecast at {moment(file.horizons[q.horizon]).toLowerCase()} exists on {tend.forecasted.toLocaleString("en-US")} of them</p>
      {#if tend.screens}
        <table class="sc-tend">
          <thead><tr><th>Coverage</th><th class="num">Recorded Screens</th><th class="num">Recorded Share</th><th class="num">95% CI</th><th class="num">Average Forecast</th></tr></thead>
          <tbody>
            {#each tend.rows as r (r.call)}
              <tr>
                <td>{@render callName(r.call)}</td>
                <td class="num">{r.n ?? "hidden"}</td>
                <td class="num">{r.share == null ? "hidden" : pct(r.share)}</td>
                <td class="num">{r.lo == null || r.hi == null ? "hidden" : `[${pct(r.lo)}, ${pct(r.hi)}]`}</td>
                <td class="num">{pct(r.avg)}</td>
              </tr>
            {/each}
          </tbody>
        </table>
      {/if}
      <ul class="facts sc-keep">
        <li>The recorded share says how often this defense used each coverage on these screens. The average forecast says what the model expected at the chosen moment. When the two sit close, the model read this group about as often as it happened</li>
        <li>Ten games give small groups. A share from 15 screens can move 20 points either way, which the interval shows, so I would treat a narrow filter as a set of clips to watch more than a team tendency</li>
        <li>Personnel and location describe the screens. They don't tell you why the defense chose its coverage</li>
        {#if Object.keys(outside.outside).length || outside.leftOut}
          <li>The model reads five coverages. For these defenses and games the data also hold {Object.entries(outside.outside).map(([c, n]) => `${n} ${outsideWord(c)}`).join(", ")}{outside.leftOut ? ` and ${outside.leftOut} five-coverage screens left out for tracking` : ""}, which this tab can't show</li>
        {/if}
      </ul>
    </section>

    <!-- The screens. -->
    <section>
      <h2>Screens</h2>
      {#if !list.length}
        <p class="sc-empty">No screens match these filters. <button type="button" class="link" onclick={reset}>Reset all filters</button></p>
      {:else}
        <div class="table-wrap">
          <table class="sc-list" class:revealed={q.reveal}>
            <colgroup>
              <col class="c-game" /><col class="c-when" /><col class="c-players" /><col class="c-defs" /><col class="c-loc" />
              <col class="c-fc" /><col class="c-trk" />{#if q.reveal}<col class="c-rec" />{/if}<col class="c-open" />
            </colgroup>
            <thead><tr>
              <th>Game</th><th>When</th><th>Handler / Screener</th><th>Their Defenders</th><th>Location</th>
              <th>Forecast · {moment(file.horizons[q.horizon])}</th><th class="num">Tracking</th>{#if q.reveal}<th>Recorded</th>{/if}<th></th>
            </tr></thead>
            <tbody>
              {#each list.slice(0, shown) as s (s.id)}
                {@const r = readOf(s)}
                <tr class:sel={sel === s.id} onclick={() => { sel = s.id; }}>
                  <td>{gameLabel(s.game).split(" · ")[0]}<small>{abbr(s.def)} defending</small></td>
                  <td>{quarterName(s.period)} {clock(s.gc)}<small>{s.sc == null ? "–" : `Shot clock ${s.sc.toFixed(0)}`}</small></td>
                  <td>{s.names[0]}<small>{s.names[1]} ({GROUP[s.groups[1]]})</small></td>
                  <td>{s.names[2]} ({GROUP[s.groups[2]]})<small>{s.names[3]} ({GROUP[s.groups[3]]})</small></td>
                  <td>{LOC[s.loc] ?? s.loc}<small>{cap(s.region)}{s.transition ? " · transition" : ""}</small></td>
                  <td>{#if r.why}<span class="muted">{r.why}</span>{:else}{#each r.top as [c, v], k (c)}<span class:second={k === 1}>{@render callName(c)} {v.toFixed(0)}%</span>{/each}{/if}</td>
                  <td class="num" title="Share of frames with a prediction from 2 s before the pick marker to the stop, and the chance's tracking quality index">{pct(s.avail)}<small>Quality {s.q ?? "–"}/5</small></td>
                  {#if q.reveal}<td>{@render callName(s.recorded)}</td>{/if}
                  <td><button type="button" class="sc-open" onclick={(ev) => { ev.stopPropagation(); open(s); }}>Open before screen</button></td>
                </tr>
              {/each}
            </tbody>
          </table>
        </div>
        {#if shown < list.length}
          <p class="sc-more"><button type="button" class="link" onclick={() => { shown += PAGE; }}>Show {Math.min(PAGE, list.length - shown)} more</button> · {shown} of {list.length.toLocaleString("en-US")} shown</p>
        {/if}
      {/if}
      <p class="meta">Screens, forecasts and recorded coverages from <code>coverage_scout.json</code> (<code>04_site/03_export_scout.R</code>), live model release <code>{file.release}</code>, built {file.generated}. Data from SkillCorner open data, Liga ACB.</p>
    </section>
  {/if}
</div>

<!-- A coverage with each defender's part in its own colour and the "+" in grey. -->
{#snippet callName(c: string)}
  {#each c.split(" + ") as part, j (j)}{#if j}<span class="cp-plus">{" + "}</span>{/if}<span class="sc-part sc-{part}">{cap(part)}</span>{/each}
{/snippet}

<style>
  .scout { max-width: 1180px; }
  .lede { margin-bottom: 18px; }
  .sc-filters { display: grid; grid-template-columns: repeat(3, minmax(0, 1fr)); gap: 12px; margin: 0 0 26px; }
  fieldset { display: flex; flex-direction: column; gap: 8px; margin: 0; padding: 10px 12px 12px; border: 1px solid var(--line); border-radius: 8px; background: var(--panel); min-width: 0; }
  legend { padding: 0 4px; color: var(--muted); font-size: 13px; font-weight: 600; }
  .sc-chips { display: flex; flex-wrap: wrap; align-items: center; gap: 4px; font-size: 13px; }
  .sc-chips > span { width: 100%; color: var(--muted); }
  .sc-chips button { padding: 2px 8px; border: 1px solid var(--line); border-radius: 999px; background: transparent; color: var(--ink); font: inherit; cursor: pointer; }
  .sc-chips button.on { border-color: var(--off); background: rgba(76, 154, 255, .16); }
  .sc-row { display: flex; align-items: center; gap: 8px; font-size: 13px; }
  .sc-row > span { color: var(--muted); }
  .sc-row select { flex: 1; min-width: 0; }
  .sc-row input[type="range"] { flex: 1; }
  .sc-reset { display: flex; align-items: flex-end; justify-content: flex-end; }
  .sc-note { color: var(--muted); font-size: 14px; }
  .sc-empty { color: var(--muted); }
  .sc-tend { width: auto; min-width: 560px; border-collapse: collapse; font-variant-numeric: tabular-nums; margin-bottom: 8px; }
  .sc-tend th, .sc-tend td { padding: 5px 12px; border-bottom: 1px solid var(--line); text-align: left; white-space: nowrap; }
  .sc-tend .num { text-align: right; }
  .sc-keep { margin-bottom: 26px; }
  .sc-list { width: 100%; table-layout: fixed; border-collapse: collapse; font-size: 14px; font-variant-numeric: tabular-nums; }
  .sc-list th { padding: 6px 8px; border-bottom: 1px solid var(--line); text-align: left; color: var(--muted); font-size: 13px; font-weight: 600; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
  .sc-list td { padding: 6px 8px; border-bottom: 1px solid var(--line); vertical-align: top; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
  .sc-list td small { display: block; color: var(--muted); font-size: 12px; overflow: hidden; text-overflow: ellipsis; }
  .sc-list .num { text-align: right; }
  .sc-list tbody tr { cursor: pointer; }
  .sc-list tbody tr:hover { background: rgba(76, 154, 255, .06); }
  .sc-list tr.sel { background: rgba(76, 154, 255, .14); }
  .sc-list td span.second { display: block; color: var(--muted); font-size: 12px; }
  .sc-list .muted { color: var(--muted); white-space: normal; }
  .c-game { width: 12%; } .c-when { width: 10%; } .c-players { width: 14%; } .c-defs { width: 15%; } .c-loc { width: 10%; }
  .c-fc { width: 16%; } .c-trk { width: 9%; } .c-rec { width: 9%; } .c-open { width: 144px; }
  .sc-open { padding: 3px 8px; border: 1px solid var(--off); border-radius: 6px; background: transparent; color: var(--off); font: inherit; font-size: 12.5px; cursor: pointer; white-space: nowrap; }
  .sc-open:hover { background: rgba(76, 154, 255, .14); }
  .sc-more { color: var(--muted); font-size: 14px; }
  .cp-plus { color: var(--muted); }
  .sc-over { color: #2E86E8; } .sc-under { color: #7CBF2E; } .sc-switch { color: #A463E8; }
  .sc-show { color: #E0A800; } .sc-drop { color: #EE5A24; }
  @media (max-width: 860px) { .sc-filters { grid-template-columns: minmax(0, 1fr); } }
</style>
