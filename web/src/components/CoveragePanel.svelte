<script lang="ts">
  // The Screen Coverage Read: drawn as a card over the backcourt while the court is at least 480 px wide
  // (Annotations.svelte). The copy under a narrower court was taken off on 2026-11-24 at the owner's request.
  //
  // The card is the Classic one: each defender's bars (the live model's forecast for his part of the coverage, from
  // what had happened by this frame), then an Expected / Actual table with right and wrong marks. The recorded
  // coverage (SkillCorner's label for the whole screen) reads "TBD" until the pick frame, then shows. The Panel look
  // (probability strips, screen picker, pause controls), the Predict / Full review switch and the Reveal button were
  // taken off on 2026-11-24 at the owner's request; the strip helpers stay in lib/coverage.ts.
  //
  // The screen is the pinned one, or, when nothing is pinned, the earliest screen whose forecast is still running
  // (lib/coverageView.svelte.ts). The forecast runs from −2 s to +1.5 s around the pick frame and stops at the
  // handler's pass, the next screen or hand-off, a dead ball or the end of the chance (export schema 2, Phase 7).
  // Frames without a forecast say why, so a blank card never looks like a loading failure. The pick frame
  // (picks.frame) is the reference marker of the data, so the status reads "Before pick marker" / "Play unfolding"
  // around it.
  //
  // Each defender's section (2026-11-28, owner's request) has two halves, row by row:
  //   left    his three options as bars of the current forecast, or with the Probability Trace switch on (at the
  //           right end of the On the Ball subheader),
  //           as traces of the forecast from 2 s before the pick marker up to this frame (never past it), with the
  //           pick marker dashed and the current moment as a thin line
  //   right   his observed cues at this frame (coverage_cues.json, 44_export_cues.R) · Depth against the screener,
  //           then his distance to the handler and to the screener with how fast each closed or opened over the
  //           last 0.08 s. Faint where a player is off camera (an estimated position). The cues name no coverage
  // The separate Observed Cues card and its toggle were folded in here the same day.
  import { cuesAt, loadCues, type CuesFile, type DefenderCues } from "../lib/cues";
  import { defenderParts, partSeries, traceOf, loadCoverage, PART_COLORS, partOf, readAt, screenAt, stopFrames, type CoverageFile, type PartRow } from "../lib/coverage";
  import { covView, forecastVisible, rawCoverage, recordedVisible, selectedScreen, setStops } from "../lib/coverageView.svelte";
  import type { Play } from "../lib/types";
  import { live, viewer } from "../lib/viewer.svelte";

  let { play }: { play: Play | null } = $props();

  let cov = $state<CoverageFile | null>(null);
  $effect(() => { if (!cov) loadCoverage().then((c) => { cov = c; if (c) setStops(stopFrames(c)); }); });
  let cues = $state.raw<CuesFile | null>(null);
  $effect(() => { if (!cues) loadCues().then((c) => { cues = c; }); });

  const frame = $derived(play ? play.frames[Math.min(live.i0, play.frames.length - 1)] : 0);
  const sel = $derived(selectedScreen(play, frame));
  const scored = $derived(sel && cov && play ? screenAt(cov, play.id, sel.pick.f) : null);
  const showForecast = $derived(!!(sel && play && forecastVisible(play.id, sel.pick.f)));
  const read = $derived(scored && cov && showForecast ? readAt(cov, scored, frame) : null);
  const shown = $derived(!!(sel && play && recordedVisible(play.id, sel.pick.f)));
  // The Actual column shows once the pick frame has passed ("TBD" before it).
  const actualShown = $derived(!!(shown && read && read.t >= 0));
  const actual = $derived(scored?.recorded.call ?? "");
  const cue = $derived(sel && cues && play ? cuesAt(cues, play.id, frame, sel.pick.f) : null);
  // The forecast so far, for the Probability Trace: [seconds, five percents] from -2 s up to this frame.
  const trace = $derived(viewer.ann.trace && scored && cov && read ? traceOf(cov, scored, frame) : []);

  // A player as the card names him: jersey number, then last name.
  const who = (id: number) => { const p = play?.players.find((q) => q.id === id); return p ? `#${p.jersey} ${p.last}` : "?"; };
  const cap = (s: string) => s.replace(/\b[a-z]/g, (c) => c.toUpperCase());
  const fmtT = (t: number) => `${t >= 0 ? "+" : "−"}${Math.abs(t).toFixed(2)} s`;
  const COVERAGE_WORD: Record<string, string> = { soft: "drop" };
  // The recorded coverage as one of the five (or the raw words for ice, blitz or none).
  const recorded = $derived.by(() => {
    // Before the pick frame the recorded coverage stays unread here too, so the reason never names ice or blitz early.
    if (!sel || !shown || sel.t < 0) return null;
    const r = rawCoverage(sel.pick);
    const use = r.use ?? "?", scr = COVERAGE_WORD[r.scr ?? ""] ?? r.scr ?? "?";
    return use === "switch" || scr === "switch" ? "switch" : `${use} + ${scr}`;
  });
  // Why a screen has no forecast. While the recorded coverage is hidden (the blind review, or before the pick frame) the reason stays general,
  // since naming ice or blitz would give the coverage away (owner's review, 2026-11-23).
  const FIVE = new Set(["over + show", "over + drop", "under + show", "under + drop", "switch"]);
  const noForecastWhy = $derived(!recorded ? "Tracking incomplete or a coverage outside the five the model reads"
    : FIVE.has(recorded) ? "Left out of the model for incomplete tracking around the screen"
    : `${cap([...new Set(recorded.split(" + "))].join(" + "))} is outside the five coverages the model reads`);

  const lead = (rows: PartRow[]) => rows.find((row) => row.top) ?? rows[0];

  // The cue beside each of the three option rows.
  const CUE_ROWS = [
    { key: "depth", label: "Depth", title: "How much higher (farther from the rim) or deeper than the screener he stands" },
    { key: "handler", label: "Handler", title: "His distance to the ball handler, and how fast it closed or opened over the last 0.08 s (ft/s)" },
    { key: "screener", label: "Screener", title: "His distance to the screener, and how fast it closed or opened over the last 0.08 s (ft/s)" },
  ] as const;
  const depthText = (v: number | null) => (v == null ? "–" : `${Math.abs(v).toFixed(1)} ft ${v >= 0 ? "higher" : "deeper"}`);
  /** Off camera at this frame (an estimated position) for either player of a cue. */
  const faint = (...ids: (number | undefined)[]) => ids.some((pid) => { const p = play?.players.find((q) => q.id === pid); return !!p && p.d[live.i0] === 0; });
  // The trace's axis: -2 s to +1.5 s across 100 units, 0-100% up 14.
  const tx = (t: number) => ((t + 2) / 3.5) * 100;
  const ty = (pct: number) => 14 - (pct / 100) * 14;
  /** One option's trace as line and area segments, broken where frames have no forecast. */
  function traceSegments(label: string): { line: string; area: string }[] {
    if (!cov) return [];
    const out: { line: string; area: string }[] = [];
    let run: [number, number][] = [];
    const flush = () => {
      if (run.length) {
        const line = run.map(([t, v]) => `${tx(t).toFixed(2)},${ty(v).toFixed(2)}`).join(" ");
        out.push({ line, area: `${tx(run[0][0]).toFixed(2)},14 ${line} ${tx(run[run.length - 1][0]).toFixed(2)},14` });
      }
      run = [];
    };
    for (const [t, pct] of trace) {
      const v = partSeries(cov.calls, pct, [label])[0];
      if (run.length && t - run[run.length - 1][0] > 0.05) flush();
      run.push([t, v]);
    }
    flush();
    return out;
  }
  // Why a screen's forecast ended, in the card's words (the stop kinds of 37_audit_timing.R).
  const STOP_WORD: Record<string, string> = { "handler pass": "handler passed", "next screen": "next screen", "dead ball": "dead ball", "chance end": "chance over" };
</script>

{#if play && sel}
  <div class="ann-card cov-card cp-classic">
    <span class="cov-title"><b>Screen Coverage Read</b>
      <i class="event-flag cov-flag" class:set={sel.t >= 0} title={sel.t >= 0 ? "Seconds since the screen was set" : "Seconds until the screen is set"}>{fmtT(sel.t)}</i></span>
    <span class="card-line"><span>Screener</span><span>{who(sel.pick.scr)}</span></span>
    <span class="card-line"><span>Ballhandler</span><span>{who(sel.pick.use)}</span></span>
    {#if sel.pinned && play}
      <!-- Pinned from the Scout tab (or the review panel): the card keeps this screen until let go. -->
      <span class="card-line cp-pin"><span>Pinned screen</span>
        <button type="button" onclick={() => { delete covView.pinned[play.id]; }} title="Let the card follow the play's screens again">Follow the play</button></span>
    {/if}
    {#if read?.pct && cov && scored}
      {@const top = read.pct.indexOf(Math.max(...read.pct))}
      {@const dp = defenderParts(cov.calls, read.pct)}
      {@render section(`On the Ball · ${who(scored.bd)}`, dp.ball, cue?.bd ?? null, scored.bd, true)}
      {@render section(`On the Screener · ${who(scored.sd)}`, dp.big, cue?.sd ?? null, scored.sd, false)}
      <!-- Expected (the model's leading option and its %) against Actual (the recorded coverage), with a mark. -->
      <span class="cov-table">
        <span></span><span></span><span class="cov-th">Expected</span><span></span><span class="cov-th">Actual</span>
        {#each [{ label: who(scored.bd), exp: lead(dp.ball).label, pct: lead(dp.ball).pct, act: partOf(actual, "ball") },
                { label: who(scored.sd), exp: lead(dp.big).label, pct: lead(dp.big).pct, act: partOf(actual, "big") },
                { label: "Combined", exp: cov.calls[top], pct: read.pct[top], act: actual }] as row, i (i)}
          <span class="cov-k" class:combined={i === 2}>{row.label}</span>
          <span></span>
          <span class="cov-exp" class:combined={i === 2}>{@render callName(row.exp)}</span>
          <span class="cov-pct" class:combined={i === 2}>{Math.round(row.pct)}%</span>
          <span></span>
          <span class="cov-act" class:tbd={!actualShown} class:combined={i === 2}>{#if actualShown}{@render callName(row.act)}{:else}TBD{/if}</span>
          <span class="cov-mark" class:right={actualShown && row.exp === row.act} class:wrong={actualShown && row.exp !== row.act} class:combined={i === 2}>{actualShown ? (row.exp === row.act ? "✓" : "✗") : " "}</span>
        {/each}
      </span>
    {:else}
      {@render status()}
    {/if}
  </div>
{/if}

{#snippet section(title: string, rows: PartRow[], c: DefenderCues | null, id: number, toggle: boolean)}
  {#if toggle}
    <!-- The Probability Trace switch, at the right end of the first defender's subheader (moved here from the Display
         panel's Annotations, owner 2026-11-28). -->
    <span class="card-head cp-head"><span>{title}</span>
      <label class="switch cp-trace-switch" title="Each option's probability over time in place of its bar: from 2 s before the pick marker up to this moment (never ahead of it), with the pick marker dashed and a thin line at the current moment. The % beside it is the current forecast">
        <span>Probability Trace</span>
        <input type="checkbox" role="switch" bind:checked={viewer.ann.trace} />
        <span class="switch-track"></span>
      </label>
    </span>
  {:else}
    <span class="card-head">{title}</span>
  {/if}
  {#each rows as row, i (row.label)}
    {@const k = CUE_ROWS[i]}
    <span class="cov-row cp-split" class:top={row.top}>
      <span class="cov-label">{cap(row.label)}</span>
      {#if viewer.ann.trace}
        {@render traceRow(row.label)}
      {:else}
        <span class="cov-bar"><span style:width="{row.pct}%" style:background={PART_COLORS[row.label]}></span></span>
      {/if}
      <span class="cov-pct">{Math.round(row.pct)}%</span>
      <span class="cp-cue-k" title={k.title}>{k.label}</span>
      {#if k.key === "depth"}
        <span class="cp-cue-v span" class:faint={faint(id, scored?.s)}>{depthText(c?.depth ?? null)}</span>
      {:else}
        {@const other = k.key === "handler" ? scored?.h : scored?.s}
        {@const d = k.key === "handler" ? c?.toHandler : c?.toScreener}
        {@const v = k.key === "handler" ? c?.onHandler : c?.onScreener}
        <span class="cp-cue-v" class:faint={faint(id, other)}>{d == null ? "–" : `${d.toFixed(1)} ft`}</span>
        <span class="cp-cue-m" class:faint={faint(id, other)}>{v == null ? "" : `${v >= 0 ? "closing" : "opening"} ${Math.abs(v).toFixed(1)}`}</span>
      {/if}
    </span>
  {/each}
{/snippet}

<!-- One option's forecast from -2 s to this frame, on a fixed -2 s to +1.5 s axis (the bar's slot, 0-100% up). -->
{#snippet traceRow(label: string)}
  <svg class="cp-trace" viewBox="0 0 100 14" preserveAspectRatio="none" aria-hidden="true">
    <rect x="0" y="0" width="100" height="14" rx="2" class="cp-trace-bg" />
    <line x1={tx(0)} x2={tx(0)} y1="0" y2="14" class="cp-trace-pick" />
    {#each traceSegments(label) as s, j (j)}
      <polygon points={s.area} fill={PART_COLORS[label]} opacity="0.22" />
      <polyline points={s.line} fill="none" stroke={PART_COLORS[label]} stroke-width="1.5" vector-effect="non-scaling-stroke" />
    {/each}
    {#if read}<line x1={tx(read.t)} x2={tx(read.t)} y1="0" y2="14" class="cp-trace-now" />{/if}
  </svg>
{/snippet}

{#snippet status()}
  {#if sel}
    <span class="cp-status">
      {#if !showForecast}
        <i>Forecast hidden while you review this play</i>
      {:else if !scored}
        <i>No forecast for this screen</i><small>{noForecastWhy}</small>
      {:else if !read}
        <i>Outside prediction range</i><small>The forecast runs from 2 s before to 1.5 s after the pick marker ({fmtT(sel.t)})</small>
      {:else if read.status === "after_stop"}
        <i>Forecast ended · {STOP_WORD[scored.stop?.kind ?? ""] ?? "episode over"}{scored.stop ? ` at ${fmtT(scored.stop.t)}` : ""}</i>
        <small>A forecast covers one screen until the handler passes, the next screen comes, the ball is dead or the chance ends</small>
      {:else if read.status === "short_history"}
        <i>Tracking too thin · {fmtT(read.t)}</i><small>The four screen players are tracked in fewer than 7 of the last 9 moments</small>
      {:else if read.status === "players_missing"}
        <i>Tracking insufficient · {fmtT(read.t)}</i><small>A screen player is not tracked at this moment</small>
      {:else if read.status === "other_possession"}
        <i>Outside this possession · {fmtT(read.t)}</i>
      {:else}
        <i class:after={read.t >= 0}>{read.t < 0 ? "Before pick marker" : "Play unfolding"} · {fmtT(read.t)}</i>
      {/if}
    </span>
  {/if}
{/snippet}

<!-- A coverage with each defender's part in its own colour and the "+" in grey. -->
{#snippet callName(c: string)}
  {#each c.split(" + ") as part, j (j)}{#if j}<span class="cp-plus">{" + "}</span>{/if}<span class="cp-part cp-{part}">{cap(part)}</span>{/each}
{/snippet}

<style>
  .cp-status { display: grid; margin-top: 2px; }
  .cp-status i { font-style: normal; font-weight: 600; }
  .cp-status i.after { color: #F5B02E; }
  .cp-status small { color: var(--muted); white-space: normal; }
  .cp-plus { color: var(--muted); }
  /* Option, bar or trace, %, then the cue's label, value and motion. Fixed columns, so nothing moves in playback. */
  .cov-row.cp-split { grid-template-columns: 46px minmax(0, 1fr) 30px 54px 42px 70px; column-gap: 6px; }
  .cp-split > .cp-cue-k { padding-left: 8px; border-left: 1px solid var(--line); }
  .cp-cue-k, .cp-cue-v, .cp-cue-m { font-weight: 400; color: var(--muted); white-space: nowrap; }
  .cp-cue-v { color: var(--ink); text-align: right; }
  .cp-cue-v.span { grid-column: span 2; text-align: left; }
  .cp-cue-m { text-align: right; }
  .faint { opacity: 0.45; }
  .cp-head { display: flex; align-items: center; justify-content: space-between; gap: 12px; }
  .cp-trace-switch { margin: 0; font-size: 10.5px; font-weight: 400; color: var(--muted); pointer-events: auto; }
  .cp-trace { display: block; width: 100%; height: 14px; overflow: visible; }
  .cp-trace-bg { fill: rgba(255, 255, 255, .07); }
  :global(:root[data-theme="light"]) .cp-trace-bg { fill: rgba(0, 0, 0, .07); }
  .cp-trace-pick { stroke: var(--muted); stroke-width: 1; stroke-dasharray: 2 2; vector-effect: non-scaling-stroke; }
  .cp-trace-now { stroke: var(--ink); stroke-width: 1; opacity: .6; vector-effect: non-scaling-stroke; }
  .cp-pin button { padding: 0; border: 0; background: none; color: var(--off); font: inherit; cursor: pointer; text-decoration: underline; }
  /* cp-switch, so the site's global .switch toggle style never reaches a coverage name. */
  .cp-over { color: #3987e5; } .cp-under { color: #199e70; } .cp-switch { color: #d55181; }
  .cp-show { color: #c98500; } .cp-drop { color: #d95926; }
</style>
