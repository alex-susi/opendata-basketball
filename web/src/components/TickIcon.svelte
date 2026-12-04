<script lang="ts" module>
  // Small icons for the trace panel's action captions, its Icons box ticked (owner, 2026-11-28). A screen is the
  // playbook's line ending in a bar (an on-ball screen with a basketball at the handler's end), a handoff a line
  // crossed by two bars, a drive a race car, a cut a pair of scissors (owner, 2026-11-30), a pass a dotted arrow, a paint touch a paintbrush, a roll a screen
  // bar with a curling dive, a slip a broken bar with a straight run (2026-12-03). Shots are a ball with a
  // tick or a cross, a rebound a backboard and hoop, a crash an arrow up into the rim. Isolations and post-ups, which have no
  // playbook mark, are short words in a box. Every icon is drawn in the caption's colour (currentColor) on a 16 × 16
  // grid. Captions take no pointer events, so hovering near the line opens the action's card, which names it.
  export const ICON_W = 16;
</script>

<script lang="ts">
  import type { PlayEvent } from "../lib/types";

  let { event, caption }: { event: PlayEvent; caption: string } = $props();

  // Which icon: the event's kind, with the cut's caption telling a crash or a pop from a cut.
  const icon = $derived(
    event.kind === "cut" ? ({ Crash: "crash", Roll: "roll", Pop: "pop", Slip: "slip" } as Record<string, string>)[caption] ?? "cut"
    : event.kind === "rebound" ? "rebound"
    : event.kind === "turnover" ? "turnover"
    : event.kind === "foul" ? "foul"
    : event.kind,
  );
  // Words for the kinds drawn as a boxed word (and anything without an icon).
  const WORDS: Record<string, string> = { isolation: "1v1", post: "POST" };
  const word = $derived(WORDS[icon] ?? caption.replace(/[^A-Za-z0-9]/g, "").slice(0, 3).toUpperCase());
  const DRAWN = new Set(["made", "missed", "pass", "pick", "off_ball_screen", "handoff", "drive", "cut", "crash", "roll", "pop", "slip", "paint", "closeout", "rebound", "foul", "turnover"]);
</script>

<svg class="tick-icon" viewBox="0 0 16 16" width="16" height="16" aria-label={caption} role="img">
  <g fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round">
    {#if icon === "made"}
      <circle cx="8" cy="8" r="6.2" /><path d="M5 8.2l2.1 2.1L11.2 6" />
    {:else if icon === "missed"}
      <circle cx="8" cy="8" r="6.2" /><path d="M5.6 5.6l4.8 4.8M10.4 5.6l-4.8 4.8" />
    {:else if icon === "pick"}
      <!-- On the ball: the playbook's screen (a line ending in a bar) with a basketball at the handler's end. -->
      <path d="M7.6 8H13.6M13.6 3.5v9" />
      <g stroke="#141822" stroke-width="0.7">
        <circle cx="4.2" cy="8" r="3.6" fill="#E8772E" />
        <path d="M0.6 8h7.2M4.2 4.4v7.2M1.7 5.4c1.3 1.4 1.3 3.8 0 5.2M6.7 5.4c-1.3 1.4-1.3 3.8 0 5.2" />
      </g>
    {:else if icon === "pass"}
      <!-- A pass: a dotted line ending in an arrowhead, as on the court (owner, 2026-12-03). -->
      <circle cx="1.8" cy="8" r="1.15" fill="currentColor" stroke="none" /><circle cx="5" cy="8" r="1.15" fill="currentColor" stroke="none" />
      <circle cx="8.2" cy="8" r="1.15" fill="currentColor" stroke="none" /><path d="M10.6 4.8L13.8 8l-3.2 3.2" />
    {:else if icon === "off_ball_screen"}
      <path d="M4 8h9.6M13.6 3.5v9" />
    {:else if icon === "handoff"}
      <path d="M2 8h12M6 4.5v7M10 4.5v7" />
    {:else if icon === "drive"}
      <!-- A race car, side on, heading right. -->
      <path d="M2.2 10.6V8.8l4-0.5 1.2-1.6h1.8l0.8 1.6 5.4 1.3v1z" /><path d="M2.4 8.6V5.2M0.8 5.2h3.4" />
      <circle cx="4" cy="11.4" r="2.4" fill="currentColor" stroke="none" /><circle cx="12.2" cy="11.4" r="2.4" fill="currentColor" stroke="none" />
    {:else if icon === "cut"}
      <!-- Scissors. -->
      <circle cx="3.6" cy="4.4" r="2.2" /><circle cx="3.6" cy="11.6" r="2.2" /><path d="M5.5 5.6L14.5 11.6M5.5 10.4L14.5 4.4" />
    {:else if icon === "crash"}
      <ellipse cx="8" cy="3.6" rx="4.5" ry="1.6" /><path d="M8 15V7.5M5.2 10.2L8 7.4l2.8 2.8" />
    {:else if icon === "roll"}
      <!-- The screen (a bar) and the screener's curling dive to the rim. -->
      <path d="M2.5 2.5v7" /><path d="M2.5 6c4.6 0 8 2.4 10.2 7" /><path d="M8.6 12.6l4.1 0.6 0.6-4.1" />
    {:else if icon === "pop"}
      <path d="M2 12h5" /><path d="M7 12l6.5-6.5M9 5.5h4.5V10" />
    {:else if icon === "slip"}
      <!-- A screen left before it was set (a broken bar) and a straight run to the rim. -->
      <path d="M2.5 2.5v1.8M2.5 6.6v1.8M2.5 10.7v1.8" /><path d="M5.2 5l8 8M8.6 13h4.6V8.4" />
    {:else if icon === "paint"}
      <!-- A paintbrush pointing up and right (owner, 2026-12-03): drawn upright, then turned 45°. A handle with a hole near
           its end flaring into the neck, a separate ferrule band, and a bristle block with a notched tip. -->
      <g transform="rotate(45 8 8)" fill="currentColor" stroke="none" fill-rule="evenodd">
        <path d="M5 5.2V0L6.2-1.4 7.1-0.2 8-1.6 8.9-0.2 9.8-1.4 11 0V5.2z" />
        <rect x="5.3" y="6" width="5.4" height="1.6" rx="0.3" />
        <path d="M5.4 8.4H10.6L9.3 10.6 9.6 16.2A1.6 1.6 0 0 1 6.4 16.2L6.7 10.6zM7.3 15.7a0.7 0.7 0 1 0 1.4 0a0.7 0.7 0 1 0-1.4 0z" />
      </g>
    {:else if icon === "closeout"}
      <path d="M1.5 8h9.5M8 5l3 3-3 3M13.8 3.5v9" />
    {:else if icon === "rebound"}
      <!-- A backboard with the rim and net. -->
      <rect x="1.5" y="1" width="13" height="8" rx="0.6" /><rect x="5.6" y="4.2" width="4.8" height="3.4" stroke-width="1.1" />
      <ellipse cx="8" cy="10.2" rx="3.2" ry="1" /><path d="M5.2 10.6l1.2 4M10.8 10.6l-1.2 4M8 11.2v3.4" stroke-width="1" />
    {:else if icon === "foul"}
      <!-- A whistle. -->
      <circle cx="6" cy="10" r="4" /><path d="M8.5 6.8L14.5 5v3.4L9.8 9" /><circle cx="6" cy="10" r="1" fill="currentColor" stroke="none" />
    {:else if icon === "turnover"}
      <path d="M3 6.5a5 5 0 0 1 9-1.5M13 9.5a5 5 0 0 1-9 1.5" /><path d="M12.3 2.5v2.8H9.5M3.7 13.5v-2.8h2.8" />
    {/if}
  </g>
  {#if !DRAWN.has(icon)}
    <rect x="0.6" y="3" width="14.8" height="10" rx="2" fill="none" stroke="currentColor" stroke-width="1.1" />
    <text x="8" y="10.6" text-anchor="middle" font-size={word.length > 3 ? 5.2 : 6.4} font-weight="800" fill="currentColor">{word}</text>
  {/if}
</svg>

<style>
  .tick-icon { display: block; overflow: visible; }
</style>
