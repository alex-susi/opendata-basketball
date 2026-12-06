<script lang="ts">
  // The Screen Coverage Prediction: drawn as a card over the backcourt while the court is at least 480 px wide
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
  //   left    his three options as one stacked trace of the forecast from 2 s before the pick marker up to this frame
  //           (never past it), with the pick marker dashed and the current moment as a thin line. The bars and the
  //           Probability Trace switch were taken off on 2026-12-03 (owner), so the trace is the only display
  //   right   his observed cues at this frame (coverage_cues.json, 04_site/02_export_cues.R) · Depth against the screener
  //           (+ higher, − deeper), then his distance to the handler and to the screener with how fast each gap
  //           changed over the last 0.08 s (+ opening, − closing). Faint where a player is off camera (an estimated position). The cues name no coverage
  // The separate Observed Cues card and its toggle were folded in here the same day.
  //
  // Move Players (owner, 2026-12-06): a switch right of the two names, under the countdown, lets the four screen
  // players be dragged on the court (Stage.svelte, lib/movePlayers.svelte.ts). Once any is moved the card shows the live
  // model's prediction for the moved players, run in the browser (lib/coverageModel.ts): each option's % with its
  // change from the real prediction beside it, the trace and the Expected column for the moved players, and the cues
  // measured from the moved positions. Reset puts the screen's players back.
  import { untrack } from "svelte";
  import { moveTarget, movedCues, movedForecast, moveView, movesOf, resetMoves, setMoveSwitch, updateMoved } from "../lib/movePlayers.svelte";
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
  const real = $derived(scored && cov && showForecast ? readAt(cov, scored, frame) : null);
  // Move Players: the screen whose players can be dragged, their moves, and the moved prediction so far.
  const target = $derived(play && scored ? moveTarget(play, frame) : null);
  const moves = $derived(target ? movesOf(target.key) : null);
  const offNow = $derived(sel ? Math.round(frame - sel.pick.f) : 0);
  $effect(() => {
    const t = target, mv = moves, off = offNow;
    if (t) untrack(() => updateMoved(t.model, t.screen, t.key, mv, off));
  });
  const moved = $derived(target ? movedForecast(target.key, moves) : null);
  const lo = $derived(target?.model.file.offsets[0] ?? 0);
  const movedPct = $derived(moved && real?.pct ? moved.p[offNow - lo]?.map((u) => 100 * u) ?? null : null);
  // The card reads the moved prediction wherever one is computed, else the real one.
  const read = $derived(real && movedPct ? { ...real, pct: movedPct } : real);
  const shown = $derived(!!(sel && play && recordedVisible(play.id, sel.pick.f)));
  // The Actual column shows once the pick frame has passed ("TBD" before it).
  const actualShown = $derived(!!(shown && read && read.t >= 0));
  const actual = $derived(scored?.recorded.call ?? "");
  const cue = $derived(target && moves ? movedCues(target, moves, offNow) : sel && cues && play ? cuesAt(cues, play.id, frame, sel.pick.f) : null);
  // The forecast so far, for the Probability Trace: [seconds, five percents] from -2 s up to this frame.
  const trace = $derived.by((): [number, number[]][] => {
    if (!scored || !cov || !read) return [];
    if (!moved) return traceOf(cov, scored, frame);
    const out: [number, number[]][] = [];
    for (let k = 0; k <= offNow - lo && k < moved.p.length; k++) {
      const p = moved.p[k];
      if (p) out.push([(k + lo) / 25, p.map((u) => 100 * u)]);
    }
    return out;
  });
  // Each option's change from the real prediction, in whole points as the card shows them (null with nothing moved).
  const realParts = $derived(cov && real?.pct && movedPct ? defenderParts(cov.calls, real.pct) : null);
  const deltaText = (d: number) => (d > 0 ? `+${d}` : d < 0 ? `−${-d}` : "±0");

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
  const noForecastWhy = $derived(!recorded ? "Tracking incomplete or a coverage outside the five the model predicts"
    : FIVE.has(recorded) ? "Left out of the model for incomplete tracking around the screen"
    : `${cap([...new Set(recorded.split(" + "))].join(" + "))} is outside the five coverages the model predicts`);

  const lead = (rows: PartRow[]) => rows.find((row) => row.top) ?? rows[0];

  // The cue beside each of the three option rows.
  const CUE_ROWS = [
    { key: "depth", label: "Depth", title: "How high he is next to the screener: + above (toward half court), − below (toward the baseline)" },
    { key: "handler", label: "Handler", title: "Gap to the ball handler and how fast it is changing (ft/s, + opening, − closing)" },
    { key: "screener", label: "Screener", title: "Gap to the screener and how fast it is changing (ft/s, + opening, − closing)" },
  ] as const;
  // Signed, no words (owner 2026-12-03): + higher (toward half court), − deeper. A gap's rate is + opening, − closing.
  const depthText = (v: number | null) => (v == null ? "–" : `${v >= 0 ? "+" : "−"}${Math.abs(v).toFixed(1)} ft`);
  const rateText = (v: number | null | undefined) => (v == null ? "" : `${v > 0 ? "−" : "+"}${Math.abs(v).toFixed(1)} ft/s`);
  /** Off camera at this frame (an estimated position) for either player of a cue. */
  const faint = (...ids: (number | undefined)[]) => ids.some((pid) => { const p = play?.players.find((q) => q.id === pid); return !!p && p.d[live.i0] === 0; });
  // The trace's axis: -2 s to +1.5 s across 100 units; the stack's shares top to bottom across 100.
  const tx = (t: number) => ((t + 2) / 3.5) * 100;
  /** The three options' stacked trace: per run of frames with a forecast (a gap breaks it), one polygon per option
   * (points "x,y ..."), the first option's band on top. Each moment's three shares are scaled to sum to 100. */
  function stackSegments(labels: string[]): string[][] {
    const file = cov;
    if (!file) return [];
    const out: string[][] = [];
    let run: { t: number; cum: number[] }[] = [];
    const flush = () => {
      if (run.length > 1) {
        out.push(labels.map((_, b) => {
          const upper = run.map((p) => `${tx(p.t).toFixed(2)},${p.cum[b].toFixed(2)}`);
          const lower = run.slice().reverse().map((p) => `${tx(p.t).toFixed(2)},${p.cum[b + 1].toFixed(2)}`);
          return [...upper, ...lower].join(" ");
        }));
      }
      run = [];
    };
    for (const [t, pct] of trace) {
      const vals = labels.map((l) => Math.max(0, partSeries(file.calls, pct, [l])[0]));
      const sum = vals.reduce((a, b) => a + b, 0) || 1;
      const cum = [0];
      for (const v of vals) cum.push(cum[cum.length - 1] + (100 * v) / sum);
      if (run.length && t - run[run.length - 1].t > 0.05) flush();
      run.push({ t, cum });
    }
    flush();
    return out;
  }
  // Why a screen's forecast ended, in the card's words (the stop kinds of 01_inputs/04_audit_timing.R).
  const STOP_WORD: Record<string, string> = { "handler pass": "handler passed", "next screen": "next screen", "dead ball": "dead ball", "chance end": "chance over" };
</script>

{#if play && sel}
  <div class="ann-card cov-card cp-classic">
    <span class="cov-title"><b>Screen Coverage Prediction</b>
      <i class="event-flag cov-flag" class:set={sel.t >= 0} title={sel.t >= 0 ? "Seconds since the screen was set" : "Seconds until the screen is set"}>{fmtT(sel.t)}</i></span>
    <!-- The two names, with the Move Players switch and its Reset button on their right, under the countdown. -->
    <div class="cp-head">
      <span class="card-line cp-who"><span>Ballhandler</span><span>{who(sel.pick.use)}</span></span>
      <span class="card-line cp-who"><span>Screener</span><span>{who(sel.pick.scr)}</span></span>
      <label class="switch cp-move" title="Drag the four screen players to see how the prediction changes">
        <input type="checkbox" role="switch" checked={moveView.on} onchange={(ev) => setMoveSwitch(ev.currentTarget.checked)} />
        <span class="switch-track"></span><span>Move Players</span>
      </label>
      <button type="button" class="cp-reset" disabled={!moves} onclick={() => resetMoves(target?.key ?? null)}
              title="Put the moved players back where they were">Reset</button>
    </div>
    {#if sel.pinned && play}
      <!-- Pinned from the Scout tab (or the review panel): the card keeps this screen until let go. -->
      <span class="card-line cp-pin"><span>Pinned screen</span>
        <button type="button" onclick={() => { delete covView.pinned[play.id]; }} title="Let the card follow the play's screens again">Follow the play</button></span>
    {/if}
    {#if read?.pct && cov && scored}
      {@const top = read.pct.indexOf(Math.max(...read.pct))}
      {@const dp = defenderParts(cov.calls, read.pct)}
      {@render section(`On Ball · ${who(scored.bd)}`, dp.ball, cue?.bd ?? null, scored.bd, realParts?.ball ?? null)}
      {@render section(`On Screen · ${who(scored.sd)}`, dp.big, cue?.sd ?? null, scored.sd, realParts?.big ?? null)}
      <!-- Expected (the model's leading option and its %) against Actual (the recorded coverage), with a mark. -->
      <span class="cov-table">
        <span></span><span></span><span class="cov-th">Expected</span><span></span><span class="cov-th">Actual</span>
        {#each [{ label: who(scored.bd), exp: lead(dp.ball).label, pct: lead(dp.ball).pct, act: partOf(actual, "ball") },
                { label: who(scored.sd), exp: lead(dp.big).label, pct: lead(dp.big).pct, act: partOf(actual, "big") },
                { label: "Combined", exp: cov.calls[top], pct: read.pct[top], act: actual }] as row, i (i)}
          <!-- The rule over the Combined row: one line across the whole row, so no cell can sit it lower. -->
          {#if i === 2}<span class="cov-sep"></span>{/if}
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

{#snippet section(title: string, rows: PartRow[], c: DefenderCues | null, id: number, realRows: PartRow[] | null)}
  <span class="card-head">{title}</span>
  <!-- One grid for the defender's three rows: colour square, option, % (and, with Move Players on, its change from the
       real prediction), then one stacked trace across all three rows, then his cues. -->
  <div class="cp-sec" class:delta={moveView.on}>
    {#each rows as row, i (row.label)}
      {@const k = CUE_ROWS[i]}
      <span class="cp-sq" style:grid-row={i + 1} style:background={PART_COLORS[row.label]}></span>
      <span class="cov-label" class:top={row.top} style:grid-row={i + 1}>{cap(row.label)}</span>
      <span class="cov-pct" class:top={row.top} style:grid-row={i + 1}>{Math.round(row.pct)}%</span>
      {#if moveView.on}
        {@const d = realRows ? Math.round(row.pct) - Math.round(realRows[i].pct) : null}
        <span class="cp-delta" class:zero={d === 0} style:grid-row={i + 1}
              title="Change from the real prediction">{d == null ? "" : deltaText(d)}</span>
      {/if}
      <span class="cp-cue-k" style:grid-row={i + 1} title={k.title}>{k.label}</span>
      {#if k.key === "depth"}
        <span class="cp-cue-v" style:grid-row={i + 1} class:faint={faint(id, scored?.s)}>{depthText(c?.depth ?? null)}</span>
      {:else}
        {@const other = k.key === "handler" ? scored?.h : scored?.s}
        {@const d = k.key === "handler" ? c?.toHandler : c?.toScreener}
        {@const v = k.key === "handler" ? c?.onHandler : c?.onScreener}
        <span class="cp-cue-v" style:grid-row={i + 1} class:faint={faint(id, other)}>{d == null ? "–" : `${d.toFixed(1)} ft`}</span>
        <span class="cp-cue-m" style:grid-row={i + 1} class:faint={faint(id, other)}>{rateText(v)}</span>
      {/if}
    {/each}
    {@render stacked(rows.map((r) => r.label))}
  </div>
{/snippet}

<!-- The defender's three options as one stacked trace from -2 s to this frame, on a fixed -2 s to +1.5 s axis, the
     first row's option on top (so each band sits level with its row). The pick marker is dashed, the current moment a
     thin line. -->
{#snippet stacked(labels: string[])}
  <svg class="cp-trace" viewBox="0 0 100 100" preserveAspectRatio="none" aria-hidden="true">
    <rect x="0" y="0" width="100" height="100" class="cp-trace-bg" />
    {#each stackSegments(labels) as seg, j (j)}
      {#each seg as band, b (b)}
        <!-- A thin dark rule round each band, so neighbouring coverages stay apart. -->
        <polygon points={band} fill={PART_COLORS[labels[b]]} fill-opacity="0.9" class="cp-band" />
      {/each}
    {/each}
    <line x1={tx(0)} x2={tx(0)} y1="0" y2="100" class="cp-trace-pick" />
    {#if read}<line x1={tx(read.t)} x2={tx(read.t)} y1="0" y2="100" class="cp-trace-now" />{/if}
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
  /* Colour square, option, %, trace, then the cue's label, value and motion. Fixed columns, so nothing moves in
     playback. The option column fits a bold "Switch", the % column "100%". The value column fits the widest gap in
     coverage_cues.json ("58.8 ft"); a signed depth ("+39.1 ft" at most) is right-aligned past its left edge into the
     room beside the short "Depth" label. So each "ft" lines up and the numbers sit close to their labels. The motion
     column fits "−23.2 ft/s" (owner, 2026-12-03). */
  .cp-sec {
    display: grid; grid-template-columns: 8px 35px 27px minmax(0, 1fr) 50px 32px 49px; grid-auto-rows: 16px;
    column-gap: 4px; row-gap: 1px; align-items: center; color: var(--muted); font-variant-numeric: tabular-nums;
  }
  .cp-sec > :global(.cov-label) { grid-column: 2; }
  .cp-sec > :global(.cov-pct) { grid-column: 3; }
  .cp-sec .top { color: var(--ink); font-weight: 600; }
  /* The colour key beside each option. The option and its % sit close together. */
  .cp-sq { grid-column: 1; width: 8px; height: 8px; border-radius: 2px; }
  .cp-band { stroke: #2B303B; stroke-width: 1; stroke-linejoin: round; vector-effect: non-scaling-stroke; }
  .cp-sec > .cp-cue-k { grid-column: 5; padding-left: 5px; border-left: 1px solid var(--line); }
  .cp-sec > .cp-cue-v { grid-column: 6; justify-self: unsafe end; }
  .cp-sec > .cp-cue-m { grid-column: 7; }
  .cp-cue-k, .cp-cue-v, .cp-cue-m { font-weight: 400; color: var(--muted); white-space: nowrap; }
  .cp-cue-v { color: var(--ink); text-align: right; }
  .cp-cue-m { text-align: right; }
  .faint { opacity: 0.45; }
  /* The two players' names sit just after their labels. */
  .cp-who { justify-content: flex-start; gap: 8px; }
  .cp-who > span:first-child { width: 70px; }
  .cp-who > span:last-child { text-align: left; }
  /* The stacked trace fills the graph column across the three rows. */
  .cp-trace { grid-column: 4; grid-row: 1 / span 3; display: block; width: 100%; height: 100%; border-radius: 3px; overflow: hidden; }
  .cp-trace-bg { fill: rgba(255, 255, 255, .07); }
  :global(:root[data-theme="light"]) .cp-trace-bg { fill: rgba(0, 0, 0, .07); }
  .cp-trace-pick { stroke: var(--muted); stroke-width: 1; stroke-dasharray: 2 2; vector-effect: non-scaling-stroke; }
  .cp-trace-now { stroke: var(--ink); stroke-width: 1; opacity: .6; vector-effect: non-scaling-stroke; }
  /* Move Players: the names on the left, the switch and Reset on the right under the countdown. */
  .cp-head { display: grid; grid-template-columns: minmax(0, 1fr) auto; column-gap: 8px; align-items: center; }
  .cp-head > .cp-who { grid-column: 1; }
  .cp-move { grid-column: 2; grid-row: 1; justify-self: end; margin: 0; font-size: 11px; gap: 5px; }
  .cp-move .switch-track { width: 24px; height: 14px; }
  .cp-move .switch-track::after { width: 8px; height: 8px; }
  .cp-move input:checked + .switch-track::after { transform: translateX(10px); }
  .cp-reset {
    grid-column: 2; grid-row: 2; justify-self: end; padding: 0 7px; border: 1px solid var(--line); border-radius: 5px;
    background: var(--raised); color: var(--ink); font: inherit; font-size: 11px; line-height: 15px; cursor: pointer;
  }
  .cp-reset:disabled { color: var(--muted); opacity: .5; cursor: default; }
  /* With Move Players on, each % is followed by its change: a column between the % and the trace. */
  .cp-sec.delta { grid-template-columns: 8px 35px 27px 22px minmax(0, 1fr) 50px 32px 49px; }
  .cp-sec.delta > .cp-trace { grid-column: 5; }
  .cp-sec.delta > .cp-cue-k { grid-column: 6; }
  .cp-sec.delta > .cp-cue-v { grid-column: 7; }
  .cp-sec.delta > .cp-cue-m { grid-column: 8; }
  .cp-delta { grid-column: 4; text-align: right; color: var(--ink); font-size: 10.5px; }
  .cp-delta.zero { color: var(--muted); }
  .cp-pin button { padding: 0; border: 0; background: none; color: var(--off); font: inherit; cursor: pointer; text-decoration: underline; }
  /* cp-switch, so the site's global .switch toggle style never reaches a coverage name. */
  .cp-over { color: #2E86E8; } .cp-under { color: #7CBF2E; } .cp-switch { color: #A463E8; }
  .cp-show { color: #E0A800; } .cp-drop { color: #EE5A24; }
</style>
