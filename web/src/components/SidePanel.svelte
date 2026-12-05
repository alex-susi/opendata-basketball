<script lang="ts">
  // Right column, level with the court (the playback controls sit above it, Controls.svelte): the Display panel and
  // the two rosters. Each team keeps its club colours whichever end it plays. A roster row ends with the player's
  // archetype on that side of the ball: its name in an outlined pill of the archetype's colour, full name and
  // probability on hover. Clicking a row makes the trace panel under the court follow that player's distance to his
  // chosen measure (clicking it again lets him go).
  //
  // Hovering a row only rings the player on the court. Clicking it opens his player card (PlayerCard.svelte) under
  // his team's roster (and follows him in the trace panel) until the row is clicked again or the card's × is pressed.
  import PlayerCard from "./PlayerCard.svelte";
  import { logoUrl } from "../lib/logos.svelte";
  import { pageText } from "../lib/theme.svelte";
  import type { Play, PlayerTrack, Role } from "../lib/types";
  import { live, viewer } from "../lib/viewer.svelte";

  import type { Snippet } from "svelte";

  // `top`: anything shown above the Display panel (the play-review panel, App.svelte).
  let { play, onskip, top }: { play: Play | null; onskip: (skip: boolean) => void; top?: Snippet } = $props();

  const sides: { role: Role; title: string }[] = [{ role: "off", title: "Offense" }, { role: "def", title: "Defense" }];
  const area = (role: Role) => (role === "off" ? live.areaOff : live.areaDef);
  const following = (id: number) => viewer.showTrace && viewer.trace === "player" && viewer.focusPid === id;

  // The annotation toggles, each placed in its box by key (ann below). Possession Context and Data Quality have no
  // toggle since 2026-12-03 (owner), so they stay off.
  const SECTIONS: { key: keyof typeof viewer.ann; label: string; title: string }[] = [
    { key: "events", label: "Event Markers", title: "Where each action happened: shots (filled if made, ringed if missed, colored by contest), passes, dribbles, drives, screens, closeouts, fouls, rebounds and turnovers" },
    { key: "defense", label: "Defensive Context", title: "Screen coverages, matchups and switches (SW), the shooter's closest defender and help defenders" },
    { key: "tracking", label: "Player Speeds", title: "How fast each player is moving, in ft/s, at the lower left of his circle" },
    { key: "glass", label: "Rebounding Roles", title: "While the shot is in the air: who crashes, gets back, stays as the safety or holds, and who boxes out (? = mostly off camera)" },
    { key: "coverage", label: "Screen Coverage", title: "On each ball screen: the model's live prediction of each defender's coverage beside what he is doing, then its prediction against the recorded coverage (TBD until the screen is set)" },
    { key: "attention", label: "Model Attention", title: "On each ball screen: how much the coverage model weighs each player (purple %). The weight shows what the model leans on. It does not show cause" },
    { key: "lanes", label: "Roll Lanes", title: "On each ball screen: the screener's straight lane to the rim (gold), each help defender's gap to it and how fast he is closing. Experimental" },
  ];

  // The player whose card is open (clicked).
  let pinned = $state<PlayerTrack | null>(null);

  function follow(p: PlayerTrack): void {
    const on = pinned?.id === p.id;
    pinned = on ? null : p;
    viewer.focusPid = on ? null : p.id;
    viewer.trace = "player";
    viewer.showTrace = true;
  }
  // A new play has new rows: let the open card go.
  $effect(() => {
    void play?.id;
    pinned = null;
  });
</script>

<aside class="side">
  {@render top?.()}
  <div class="panel display">
    <div class="panel-head">
      <h2>Display</h2>
      <!-- What happens at the end of a play: replay it, or go on to the next one in the possession list. -->
      <label class="switch two-way" title="At the end of a play: replay it or go to the next one">
        <span class:on={viewer.atEnd === "loop"}>Loop</span>
        <input type="checkbox" role="switch" aria-label="Play the next play at the end" checked={viewer.atEnd === "next"}
               onchange={(ev) => (viewer.atEnd = ev.currentTarget.checked ? "next" : "loop")} />
        <span class="switch-track"></span>
        <span class:on={viewer.atEnd === "next"}>Next play</span>
      </label>
    </div>
    <!-- Two columns of toggles, related ones boxed together (owner, 2026-12-03), laid out as three rows so the boxes
         side by side start level. Left: the hulls, the player labels, then the play's actions. Right: court control
         and dead ball (unboxed, padded like a box so they line up with the hulls), the motion box, then the screen
         model's three. The Court Control readout opens under both columns. -->
    <div class="disp-grid">
      <div class="disp-box">
        <label class="toggle"><input type="checkbox" style:accent-color={play?.colors.off.fill} bind:checked={viewer.showOff} />Offensive hull</label>
        <label class="toggle"><input type="checkbox" style:accent-color={play?.colors.def.fill} bind:checked={viewer.showDef} />Defensive hull</label>
      </div>
      <div class="disp-box plain">
        <label class="toggle" title="Which team would reach a pass to each spot first. Pale is a toss-up">
          <input type="checkbox" bind:checked={viewer.showControl} />Court control
        </label>
        <label class="toggle"><input type="checkbox" checked={viewer.skipDead} onchange={(ev) => onskip(ev.currentTarget.checked)} />Skip dead ball</label>
      </div>
      <div class="disp-box">
        <label class="toggle" title="Each player's archetype on his circle">
          <input type="checkbox" bind:checked={viewer.showArch} />Player archetypes
        </label>
        <label class="toggle" title="G, F or C on each player, from his offensive archetype">
          <input type="checkbox" bind:checked={viewer.ann.groups} />Player groups
        </label>
      </div>
      <div class="disp-box">
        <label class="toggle" title="Where each player and the ball were over the last 0.6 s. Longer trail, faster player">
          <input type="checkbox" bind:checked={viewer.showTrails} />Player trails
        </label>
        {@render ann("tracking")}
      </div>
      <div class="disp-box">{@render ann("events")}{@render ann("defense")}{@render ann("glass")}</div>
      <div class="disp-box">{@render ann("coverage")}{@render ann("attention")}{@render ann("lanes")}</div>
    </div>
    {#if viewer.showControl && play}
      <!-- Each team's share of the court: who would reach the ball first if it went to each spot. -->
      {@const off = live.control ? (viewer.controlScope === "half" ? live.control.half : live.control.court) : null}
      <div class="control-read">
        {#if off != null}
          <div class="control-shares" title={viewer.controlScope === "half"
            ? "Share of the half the offense attacks that each team would reach first if the ball went there now"
            : "Share of the whole court each team would reach first if the ball went there now"}>
            {#each [["off", off], ["def", 1 - off]] as const as [role, share] (role)}
              <i style:background={play.colors[role].fill}></i><span>{role === "off" ? play.off : play.def}</span><b>{Math.round(share * 100)}%</b>
            {/each}
          </div>
        {:else}
          <span class="control-note">Court control needs five players a side and the ball in view.</span>
        {/if}
        <div class="seg control-scope" role="radiogroup" aria-label="Court control over">
          <button type="button" role="radio" aria-checked={viewer.controlScope === "court"} class:on={viewer.controlScope === "court"}
                  title="Shares of the whole court" onclick={() => (viewer.controlScope = "court")}>Full</button>
          <button type="button" role="radio" aria-checked={viewer.controlScope === "half"} class:on={viewer.controlScope === "half"}
                  title="Shares of the frontcourt only" onclick={() => (viewer.controlScope = "half")}>Half</button>
        </div>
      </div>
    {/if}
  </div>

  {#each sides as side}
    {@const kit = play?.colors[side.role]}
    {@const logo = play ? logoUrl(side.role === "off" ? play.offTeam : play.defTeam) : null}
    <div class="panel roster" style:--kit-fill={kit?.fill} style:--kit-ink={kit?.ink} style:--kit-text={pageText(kit?.text)}>
      <div class="roster-head">
        <h2>{#if logo}<img class="roster-logo" src={logo} alt="" />{/if}{play ? (side.role === "off" ? play.off : play.def) : ""}</h2>
        <p class="roster-sub">
          <span>{side.title}</span>{#if play && area(side.role) != null}<span class="hull" title="Floor area inside the team's outermost players (convex hull)">Hull {area(side.role)} ft²</span>{/if}
        </p>
      </div>
      <ul>
        {#each play?.players.filter((p) => p.role === side.role) ?? [] as p (p.id)}
          <!-- svelte-ignore a11y_click_events_have_key_events, a11y_no_noninteractive_element_interactions -->
          <li class:bench={!live.onCourt.includes(p.id)} class:has-ball={live.handler === p.id} class:following={following(p.id)}
              class:pinned={pinned?.id === p.id}
              title="Open his card and follow him in the trace panel"
              onmouseenter={() => (viewer.hoverPid = p.id)} onmouseleave={() => (viewer.hoverPid = null)} onclick={() => follow(p)}>
            <span class="num">{p.jersey}</span><span class="name" title={p.name}>{p.name}</span><span class="ball-mark"></span>
            {#if p.arch}
              <span class="arch" style:--arch-color={`var(--arch-${p.arch.slot})`}
                    title={`${p.arch.name} · ${Math.round(p.arch.p * 100)}% likely`}>{p.arch.short}</span>
            {/if}
          </li>
        {/each}
      </ul>
    </div>
    {#if play && pinned?.role === side.role}
      <PlayerCard p={pinned} kit={play.colors[side.role]} inline onclose={() => { pinned = null; viewer.focusPid = null; }} />
    {/if}
  {/each}
</aside>

{#snippet ann(key: keyof typeof viewer.ann)}
  {@const sec = SECTIONS.find((x) => x.key === key)}
  {#if sec}<label class="toggle" title={sec.title}><input type="checkbox" bind:checked={viewer.ann[sec.key]} />{sec.label}</label>{/if}
{/snippet}

