<script lang="ts">
  // A narrow timeline under the court, shown while the trace panel is folded: a + at its left that opens the panel
  // again, then the play's actions as the trace panel's icons (TickIcon.svelte) over a rail with the part already
  // played filled and a white playhead (owner, 2026-12-03, in place of plain marks). Actions at the same frame stack, and
  // icons that would overlap spread sideways, each with a leader to its tick on the rail, as in the trace panel
  // (lib/sequence.ts, stackIcons). The
  // strip is as tall as the play's tallest stack, so it changes height only between plays. Hovering an icon or a tick
  // opens its card (ActionCard.svelte); clicking or dragging seeks.
  import { toPage } from "../lib/fit.svelte";
  import ActionCard from "./ActionCard.svelte";
  import TickIcon, { ICON_W } from "./TickIcon.svelte";
  import { clamp } from "../lib/geometry";
  import { caption, layoutTimeline, stackIcons, type Tick, type Timeline } from "../lib/sequence";
  import type { Play } from "../lib/types";
  import { viewer } from "../lib/viewer.svelte";

  let { play, seq }: { play: Play | null; seq: number[] } = $props();

  // ROW px per icon in a stack, FAN px of leader under a stack, the rail RAIL px under the icon band.
  const PAD = 12, ROW = 17, FAN = 8, RAIL = 8;
  let width = $state(0);
  let svg = $state<SVGSVGElement>();
  // Raw, so includes() compares the ticks themselves rather than proxies of them.
  let hoverTicks = $state.raw<Tick[]>([]);
  let box = $state<DOMRect | null>(null);

  const plotW = $derived(Math.max(10, width - 2 * PAD));
  const empty: Timeline = { ticks: [], cuts: [], marks: [] };
  const timeline = $derived(play && seq.length && plotW > 10 ? layoutTimeline(play, seq, plotW, () => 0) : empty);
  const end = $derived(Math.max(1, seq.length - 1));
  const xNow = $derived(PAD + (viewer.pos / end) * plotW);
  const stacks = $derived(stackIcons(timeline.ticks, plotW, ICON_W + 2));
  const band = $derived(Math.max(ROW + 2, ...stacks.map((st) => st.ticks.length * ROW + (st.lifted ? FAN : 0) + 2)));
  const MID = $derived(band + RAIL);
  const H = $derived(MID + 6);

  const fracAt = (ev: PointerEvent) => clamp((toPage(ev.clientX - svg!.getBoundingClientRect().left) - PAD) / plotW, 0, 1);
  function seek(ev: PointerEvent): void {
    if (seq.length) viewer.pos = fracAt(ev) * (seq.length - 1);
  }
  function hover(ev: PointerEvent): void {
    box = svg!.getBoundingClientRect();
    const x = toPage(ev.clientX - box.left), y = toPage(ev.clientY - box.top);
    // Over the icons: the stack under the pointer. On the rail: the ticks near it.
    const stack = y < band ? stacks.find((st) => Math.abs(PAD + st.x - x) <= ICON_W / 2 + 1) : undefined;
    const near = stack ? stack.ticks : timeline.ticks.filter((t) => Math.abs(PAD + t.frac * plotW - x) < 6).sort((a, b) => a.k - b.k);
    if (near.length !== hoverTicks.length || near.some((t, n) => t !== hoverTicks[n])) hoverTicks = near;
    if (svg!.hasPointerCapture(ev.pointerId)) seek(ev);
  }
</script>

<div class="panel strip">
  <!-- Opens the full trace panel again (its − folds it back to this strip). -->
  <button type="button" class="fold-btn" title="Expand the trace panel" aria-label="Expand the trace panel" aria-expanded="false"
          onclick={() => (viewer.showTrace = true)}>+</button>
  <div class="strip-plot" bind:clientWidth={width}>
  {#if play && width > 0}
    <svg bind:this={svg} {width} height={H} role="slider" aria-label="The play's timeline; click to move playback" tabindex="-1"
         aria-valuenow={Math.round(viewer.pos)} aria-valuemin={0} aria-valuemax={seq.length - 1}
         onpointerdown={(ev) => { svg!.setPointerCapture(ev.pointerId); seek(ev); }} onpointermove={hover}
         onpointerleave={() => (hoverTicks = [])}>
      <rect class="strip-hit" x="0" y="0" {width} height={H} />
      <line class="strip-rail" x1={PAD} x2={PAD + plotW} y1={MID} y2={MID} />
      <line class="strip-played" x1={PAD} x2={xNow} y1={MID} y2={MID} />
      {#each timeline.cuts as c}
        <line class="strip-cut" x1={PAD + c * plotW} x2={PAD + c * plotW} y1={MID + 3} y2={MID + 7}><title>Footage skips here</title></line>
      {/each}
      <!-- Each action's tick on the rail, joined to its icon (or its stack) by a leader. -->
      {#each stacks as st}
        {#each st.ticks as t}
          {@const x = PAD + t.frac * plotW}
          <line class="strip-leader" x1={x} y1={MID - 4} x2={PAD + st.x} y2={band - (st.lifted ? FAN : 1)} />
          <line class="strip-mark {t.event.kind}" class:on={hoverTicks.includes(t)} x1={x} x2={x} y1={MID - 4} y2={MID + 4} />
        {/each}
      {/each}
      <line class="strip-head" x1={xNow} x2={xNow} y1={MID - 7} y2={H - 1} />
    </svg>
    <div class="strip-icons" style:left="{PAD}px" style:width="{plotW}px" style:height="{band}px" aria-hidden="true">
      {#each stacks as st}
        <div class="icon-stack" style:left="{st.x}px" style:bottom="{st.lifted ? FAN : 1}px">
          {#each st.ticks as t}
            <span class="tick-icon-cell {t.event.kind}" class:on={hoverTicks.includes(t)}><TickIcon event={t.event} caption={caption(t.event)} /></span>
          {/each}
        </div>
      {/each}
    </div>
    {#if hoverTicks.length && box}
      <ActionCard {play} ticks={hoverTicks} x={toPage(box.left) + PAD + hoverTicks[0].frac * plotW} y={toPage(box.top)} up />
    {/if}
  {/if}
  </div>
</div>
