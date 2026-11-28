<script lang="ts">
  // The Observed Cues card (coverage product plan Phase 7, 2026-11-28): drawn under the Screen Coverage Read card
  // while the Display panel's Observed Cues toggle is on (Annotations.svelte). It follows the same screen as the read
  // (lib/coverageView.svelte.ts) and shows what the tracking measures at this frame for the two screen defenders:
  //   Depth      how much higher (farther from the rim) or deeper than the screener he stands
  //   Handler    his distance to the ball handler, and how fast it closed or opened over the last 0.2 s
  //   Screener   the same to the screener
  // These come from coverage_cues.json (44_export_cues.R), the numbers the live model reads, from this frame and the
  // 0.4 s before it only. The plan keeps them apart from the forecast and the recorded coverage, so the card names
  // no coverage. A value whose players include one off camera (an estimated position this frame) is drawn faint.
  import { cuesAt, loadCues, type CuesFile, type DefenderCues } from "../lib/cues";
  import { selectedScreen } from "../lib/coverageView.svelte";
  import type { Play } from "../lib/types";
  import { live } from "../lib/viewer.svelte";

  let { play }: { play: Play | null } = $props();

  let cues = $state<CuesFile | null>(null);
  let missing = $state(false);
  $effect(() => { if (!cues && !missing) loadCues().then((c) => { cues = c; missing = !c; }); });

  const frame = $derived(play ? play.frames[Math.min(live.i0, play.frames.length - 1)] : 0);
  const sel = $derived(selectedScreen(play, frame));
  const screen = $derived(sel && cues && play ? cues.possessions[play.id]?.find((s) => s.f0 === sel.pick.f) ?? null : null);
  const read = $derived(sel && cues && play ? cuesAt(cues, play.id, frame, sel.pick.f) : null);
  // The four players of the screen as the cues file names them (the court's screen record has no defenders).
  const four = $derived(screen ? { h: screen.h, s: screen.s, bd: screen.bd_id, sd: screen.sd_id } : null);

  const who = (id: number | undefined) => { const p = play?.players.find((q) => q.id === id); return p ? `#${p.jersey} ${p.last}` : "?"; };
  /** Off camera this frame (an estimated position). */
  const est = (id: number | undefined) => { const p = play?.players.find((q) => q.id === id); return !!p && p.d[live.i0] === 0; };
  const fmtT = (t: number) => `${t >= 0 ? "+" : "−"}${Math.abs(t).toFixed(2)} s`;
  const ft = (v: number | null) => (v == null ? "not tracked" : `${v.toFixed(1)} ft`);
  const depth = (v: number | null) => (v == null ? "not tracked" : `${Math.abs(v).toFixed(1)} ft ${v >= 0 ? "higher" : "deeper"}`);
  const move = (v: number | null) => (v == null ? "" : `${v >= 0 ? "closing" : "opening"} ${Math.abs(v).toFixed(1)} ft/s`);
</script>

{#if play && sel}
  <div class="ann-card cov-card cues-card">
    <span class="cov-title"><b>Observed Cues</b>
      <i class="event-flag cov-flag" class:set={sel.t >= 0} title={sel.t >= 0 ? "Seconds since the screen was set" : "Seconds until the screen is set"}>{fmtT(sel.t)}</i></span>
    {#if !cues}
      <span class="cp-status"><i>{missing ? "Cues not exported" : "Loading cues"}</i>{#if missing}<small>Run 44_export_cues.R</small>{/if}</span>
    {:else if !screen || !four}
      <span class="cp-status"><i>No cues for this screen</i><small>Cues cover the screens the coverage model reads</small></span>
    {:else if !read}
      <span class="cp-status"><i>Outside the cue window</i><small>Cues run from 2 s before to 1.5 s after the pick marker</small></span>
    {:else}
      {@render defender(`On the Ball · ${who(four.bd)}`, read.bd, four.bd)}
      {@render defender(`On the Screener · ${who(four.sd)}`, read.sd, four.sd)}
      <small class="cues-note">What the tracking shows at this moment. Faint means a player is off camera and his position is estimated</small>
    {/if}
  </div>
{/if}

{#snippet defender(title: string, c: DefenderCues, id: number | undefined)}
  <span class="card-head">{title}</span>
  <span class="cues-grid">
    <span class="cues-k" title="How much higher (farther from the rim) or deeper than the screener he stands">Depth</span>
    <span class="cues-v" class:faint={est(id) || est(four?.s)}>{depth(c.depth)}</span>
    <span class="cues-m"></span>
    <span class="cues-k" title="His distance to the ball handler, and how fast it closed or opened over the last 0.2 s">Handler</span>
    <span class="cues-v" class:faint={est(id) || est(four?.h)}>{ft(c.toHandler)}</span>
    <span class="cues-m" class:faint={est(id) || est(four?.h)}>{move(c.onHandler)}</span>
    <span class="cues-k" title="His distance to the screener, and how fast it closed or opened over the last 0.2 s">Screener</span>
    <span class="cues-v" class:faint={est(id) || est(four?.s)}>{ft(c.toScreener)}</span>
    <span class="cues-m" class:faint={est(id) || est(four?.s)}>{move(c.onScreener)}</span>
  </span>
{/snippet}

<style>
  .cp-status { display: grid; margin-top: 2px; }
  .cp-status i { font-style: normal; font-weight: 600; }
  .cp-status small { color: var(--muted); white-space: normal; }
  /* Fixed columns, so the values never move the card as they change: label, distance or depth, motion. */
  .cues-grid { display: grid; grid-template-columns: 62px 98px 1fr; column-gap: 8px; row-gap: 1px; font-variant-numeric: tabular-nums; white-space: nowrap; }
  .cues-k { color: var(--muted); }
  .cues-v { text-align: right; }
  .cues-m { text-align: right; color: var(--muted); }
  .faint { opacity: 0.45; }
  .cues-note { display: block; margin-top: 6px; color: var(--muted); white-space: normal; font-size: 11px; line-height: 1.35; }
</style>
