<script lang="ts" module>
  // Small icons for the trace panel's action captions, its Icons switch on (owner, 2026-11-28). They borrow the
  // playbook's marks where there is one: a screen is a line ending in a bar, a drive a squiggly (dribbling) arrow, a
  // cut a straight arrow, a handoff a line crossed by two bars. Shots are a ball with a tick or a cross, a rebound a
  // rim with the ball coming off it, a crash an arrow up into the rim. Isolations and post-ups, which have no
  // playbook mark, are short words in a box. Every icon is drawn in the caption's colour (currentColor) on a 16 × 16
  // grid. Captions take no pointer events, so hovering near the line opens the action's card, which names it.
  export const ICON_W = 16;
</script>

<script lang="ts">
  import type { PlayEvent } from "../lib/types";

  let { event, caption }: { event: PlayEvent; caption: string } = $props();

  // Which icon: the event's kind, with the cut's caption telling a crash or a pop from a cut.
  const icon = $derived(
    event.kind === "cut" ? (caption === "Crash" ? "crash" : caption === "Pop" ? "pop" : "cut")
    : event.kind === "rebound" ? "rebound"
    : event.kind === "turnover" ? "turnover"
    : event.kind === "foul" ? "foul"
    : event.kind,
  );
  // Words for the kinds drawn as a boxed word (and anything without an icon).
  const WORDS: Record<string, string> = { isolation: "1v1", post: "POST" };
  const word = $derived(WORDS[icon] ?? caption.replace(/[^A-Za-z0-9]/g, "").slice(0, 3).toUpperCase());
  const DRAWN = new Set(["made", "missed", "pick", "off_ball_screen", "handoff", "drive", "cut", "crash", "pop", "closeout", "rebound", "foul", "turnover"]);
</script>

<svg class="tick-icon" viewBox="0 0 16 16" width="16" height="16" aria-label={caption} role="img">
  <g fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round">
    {#if icon === "made"}
      <circle cx="8" cy="8" r="6.2" /><path d="M5 8.2l2.1 2.1L11.2 6" />
    {:else if icon === "missed"}
      <circle cx="8" cy="8" r="6.2" /><path d="M5.6 5.6l4.8 4.8M10.4 5.6l-4.8 4.8" />
    {:else if icon === "pick"}
      <!-- On the ball: the screen's bar with the ball (a dot) at the handler's end. -->
      <path d="M8 14.5V5M3.5 5h9" /><circle cx="8" cy="14" r="1.6" fill="currentColor" stroke="none" />
    {:else if icon === "off_ball_screen"}
      <path d="M8 14.5V5M3.5 5h9" />
    {:else if icon === "handoff"}
      <path d="M2 8h12M6 4.5v7M10 4.5v7" />
    {:else if icon === "drive"}
      <path d="M2 12.5c1.2-1.5 2.2 0.6 3.4-0.9s1-2.9 2.3-3.3 2-1.1 2.9-2.4" /><path d="M8.3 4.3l3.2-1.2-0.5 3.4" />
    {:else if icon === "cut"}
      <path d="M2.5 13.5L12.5 3.5M7 3.5h5.5V9" />
    {:else if icon === "crash"}
      <ellipse cx="8" cy="3.6" rx="4.5" ry="1.6" /><path d="M8 15V7.5M5.2 10.2L8 7.4l2.8 2.8" />
    {:else if icon === "pop"}
      <path d="M2 12h5" /><path d="M7 12l6.5-6.5M9 5.5h4.5V10" />
    {:else if icon === "closeout"}
      <path d="M1.5 8h9.5M8 5l3 3-3 3M13.8 3.5v9" />
    {:else if icon === "rebound"}
      <ellipse cx="8" cy="4" rx="5" ry="1.7" /><path d="M5 5.6l1 3.4M11 5.6l-1 3.4" /><circle cx="12" cy="12.2" r="2.3" />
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
