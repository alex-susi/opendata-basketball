<script lang="ts">
  // The court canvas: runs the animation clock, draws each frame and records video on request. Clicking a player
  // makes the trace panel follow his distance to the nearest opponent; clicking him again lets him go.
  import { toPage } from "../lib/fit.svelte";
  import { onMount } from "svelte";
  import { attentionAt, lanesAt, loadCoverageAttention, loadCoverageLanes, type AttentionFile, type LanesFile } from "../lib/coverage";
  import { drawScene, GROUP_OF_ARCHETYPE, type PlayerGroup } from "../lib/draw";
  import Annotations from "./Annotations.svelte";
  import { selectedPickFrame } from "../lib/coverageView.svelte";
  import { moveTarget, moveView, movesOf, setMove, type MoveTarget } from "../lib/movePlayers.svelte";
  import { FPS } from "../lib/sequence";
  import type { Play } from "../lib/types";
  import { live, season, viewer } from "../lib/viewer.svelte";

  /** onend: called once when a play has run to its end and the Display panel says to go on to the next play. */
  let { play, seq, note, onend }: { play: Play | null; seq: number[]; note: string; onend?: () => void } = $props();

  const END_HOLD = 1.2;   // seconds to rest on the last frame before looping
  let canvas: HTMLCanvasElement;
  let stage: HTMLDivElement;
  let recorder: MediaRecorder | null = null;
  let hold = 0, lastTs = 0, drawn = 0;
  let ended: Play | null = null;   // the play onend was last called for
  let framed = false;   // the canvas carries its own header: from the start of a recording until its last frame is flushed
  let pointer = $state(false);   // the pointer is over a player
  let hits: { id: number; x: number; y: number; r: number }[] = [];   // player dots last drawn, for clicks
  // Move Players: the screen whose players can be dragged at the frame last drawn, the drawing's scale, and the drag
  // under way (pointer start in page pixels, the player's offset when it began).
  let target: MoveTarget | null = null;
  let scale = { s: 1, f: 1 as 1 | -1 };
  let drag: { pid: number; key: string; x0: number; y0: number; d0: [number, number]; moved: boolean } | null = null;
  let swallowClick = false;
  let grab = $state(false);   // the pointer is over a player that can be dragged
  // The live coverage model's attention, fetched the first time the Model Attention toggle is on.
  let att: AttentionFile | null = null;
  $effect(() => { if (viewer.ann.attention && !att) loadCoverageAttention().then((a) => { att = a; }); });
  // The roll-lane experiment's inputs, fetched the first time the Roll Lanes toggle is on.
  let lanes: LanesFile | null = null;
  $effect(() => { if (viewer.ann.lanes && !lanes) loadCoverageLanes().then((f) => { lanes = f; }); });
  // Player Groups: each player's G / F / C from his offensive archetype (playstyle.json, by canonical id).
  const groups = $derived.by((): Map<number, PlayerGroup> | null => {
    const style = season.style;
    if (!viewer.ann.groups || !play || !style) return null;
    const out = new Map<number, PlayerGroup>();
    for (const p of play.players) {
      const top = style.players[String(p.canon ?? p.id)]?.off?.top;
      const g = top ? GROUP_OF_ARCHETYPE[top] : undefined;
      if (g) out.set(p.id, g);
    }
    return out;
  });

  function advance(ts: number): void {
    const dt = Math.min(0.1, (ts - lastTs) / 1000);
    lastTs = ts;
    if (!play || !viewer.playing) return;
    const end = seq.length - 1;
    if (viewer.pos < end) {
      hold = 0;
      viewer.pos = Math.min(end, viewer.pos + dt * FPS * viewer.speed);
      return;
    }
    hold += dt;
    if (recorder) finishRecording(true);
    else if (hold < END_HOLD) return;
    else if (viewer.atEnd === "next" && onend) {
      // Once per play: the next one loads asynchronously and this frame may come round again meanwhile.
      if (ended !== play) {
        ended = play;
        onend();
      }
    }
    else viewer.pos = 0;
  }

  function render(ctx: CanvasRenderingContext2D): void {
    const focusPid = viewer.showTrace && viewer.trace === "player" ? viewer.focusPid : null;
    const k = Math.min(Math.max(Math.floor(viewer.pos), 0), seq.length - 1);
    // Both overlays follow the screen the coverage read follows (pinned, or the earliest window: coverageView.svelte.ts).
    const f0 = (viewer.ann.attention || viewer.ann.lanes) && play && seq.length ? selectedPickFrame(play, play.frames[seq[k]]) : null;
    const attention = viewer.ann.attention && att && play && seq.length ? attentionAt(att, play.id, play.frames[seq[k]], f0) : null;
    const laneFrame = viewer.ann.lanes && lanes && play && seq.length ? lanesAt(lanes, play.id, play.frames[seq[k]], f0) : null;
    target = play && seq.length ? moveTarget(play, play.frames[seq[k]]) : null;
    const moves = target ? { by: movesOf(target.key), movable: target.movable } : null;
    const info = drawScene(ctx, stage.clientWidth, stage.clientHeight, window.devicePixelRatio || 1, play, seq, viewer.pos,
                           { ...viewer, focusPid, sample: season.sample, attention, lanes: laneFrame, groups, moves }, framed);
    if (!info) return;
    if (info.gameClock !== live.gameClock) live.gameClock = info.gameClock;
    if (info.shotClock !== live.shotClock) live.shotClock = info.shotClock;
    if (info.handler !== live.handler) live.handler = info.handler;
    const round = (v: number) => Math.round(v * 100) / 100;
    const ctl = info.control == null ? null : { court: round(info.control.court), half: round(info.control.half) };
    const had = live.control;
    if ((ctl?.court !== had?.court || ctl?.half !== had?.half) && (drawn % 6 === 0 || !viewer.playing)) live.control = ctl;
    hits = info.hits;
    scale = info.scale;
    const b = info.box, was = live.box;
    if (!was || was.left !== b.left || was.top !== b.top || was.w !== b.w || was.h !== b.h || was.backLeft !== b.backLeft || was.floorRight !== b.floorRight) live.box = b;
    // The cards and rosters follow the frame a few times a second while playing (every frame when paused).
    if ((drawn % 4 === 0 || !viewer.playing) && info.i0 !== live.i0) live.i0 = info.i0;
    if (info.onCourt.length !== live.onCourt.length || info.onCourt.some((id, i) => id !== live.onCourt[i])) live.onCourt = info.onCourt;
    // Areas change every frame; refresh the text a few times a second, or at once when paused.
    if (drawn++ % 6 === 0 || !viewer.playing) {
      const round = (v: number | null) => (v == null ? null : Math.round(v));
      if (round(info.areaOff) !== live.areaOff) live.areaOff = round(info.areaOff);
      if (round(info.areaDef) !== live.areaDef) live.areaDef = round(info.areaDef);
    }
  }

  // The player under a click, if any (the nearest dot whose disc holds the point).
  function playerAt(ev: MouseEvent): number | null {
    const box = canvas.getBoundingClientRect(), x = toPage(ev.clientX - box.left), y = toPage(ev.clientY - box.top);
    let best: number | null = null, bestD = Infinity;
    for (const h of hits) {
      const d = Math.hypot(h.x - x, h.y - y);
      if (d <= h.r + 4 && d < bestD) { best = h.id; bestD = d; }
    }
    return best;
  }

  function onClick(ev: MouseEvent): void {
    // A drag ends with a click on the same spot: it moved the player and does not also follow him.
    if (swallowClick) { swallowClick = false; return; }
    const pid = playerAt(ev);
    if (pid == null) return;
    const same = viewer.trace === "player" && viewer.focusPid === pid && viewer.showTrace;
    viewer.focusPid = same ? null : pid;
    viewer.trace = "player";
    viewer.showTrace = true;
  }

  // Move Players: pressing on one of the screen's four players starts a drag (and pauses the play); moving the pointer
  // moves him by the same distance in feet, at every frame.
  function onPointerDown(ev: PointerEvent): void {
    const pid = target ? playerAt(ev) : null;
    if (!target || pid == null || !target.movable.has(pid)) return;
    const d0 = moveView.moves[target.key]?.[pid] ?? [0, 0];
    drag = { pid, key: target.key, x0: toPage(ev.clientX), y0: toPage(ev.clientY), d0: [d0[0], d0[1]], moved: false };
    moveView.dragging = pid;
    viewer.playing = false;
    canvas.setPointerCapture(ev.pointerId);
    ev.preventDefault();
  }
  function onPointerMove(ev: PointerEvent): void {
    if (!drag) {
      const pid = playerAt(ev);
      pointer = pid != null;
      grab = pid != null && !!target?.movable.has(pid);
      return;
    }
    const dx = toPage(ev.clientX) - drag.x0, dy = toPage(ev.clientY) - drag.y0;
    if (Math.hypot(dx, dy) > 2) drag.moved = true;
    // Pixels to feet: x runs with the drawing's direction, y against the screen's.
    const k = 1 / (scale.f * scale.s);
    setMove(drag.key, drag.pid, drag.d0[0] + dx * k, drag.d0[1] - dy * k);
  }
  function onPointerUp(ev: PointerEvent): void {
    if (!drag) return;
    swallowClick = drag.moved;
    drag = null;
    moveView.dragging = null;
    if (canvas.hasPointerCapture(ev.pointerId)) canvas.releasePointerCapture(ev.pointerId);
  }

  // Record the canvas while the play runs once from the start, then hand the file to the browser.
  function startRecording(): void {
    const mime = ["video/mp4;codecs=avc1", "video/webm;codecs=vp9", "video/webm"].find((m) => window.MediaRecorder && MediaRecorder.isTypeSupported(m));
    if (!play || !mime) {
      viewer.recording = false;
      if (!mime) window.alert("This browser cannot record the canvas. Try a current Chrome, Edge or Firefox.");
      return;
    }
    const chunks: Blob[] = [], name = `${play.id}.${mime.startsWith("video/mp4") ? "mp4" : "webm"}`;
    const active = new MediaRecorder(canvas.captureStream(30), { mimeType: mime, videoBitsPerSecond: 8e6 });
    let keep = false;
    active.ondataavailable = (ev) => { if (ev.data.size) chunks.push(ev.data); };
    active.onstop = () => {
      framed = false;
      if (!keep) return;
      const link = document.createElement("a");
      link.href = URL.createObjectURL(new Blob(chunks, { type: mime.split(";")[0] }));
      link.download = name;
      link.click();
      setTimeout(() => URL.revokeObjectURL(link.href), 10000);
    };
    finishRecording = (save: boolean) => {
      keep = save;
      recorder = null;
      viewer.recording = false;
      if (save) viewer.playing = false;
      setTimeout(() => {
        if (active.state === "inactive") framed = false; else active.stop();
      }, save ? 250 : 0);
    };
    recorder = active;
    framed = true;
    viewer.pos = 0;
    viewer.playing = true;
    // Start on the next frame, once the canvas has been redrawn with its header.
    requestAnimationFrame(() => { if (recorder === active) active.start(); });
  }
  let finishRecording: (save: boolean) => void = () => {};

  // The side panel flips viewer.recording; a new play also clears it.
  $effect(() => {
    if (viewer.recording && !recorder) startRecording();
    else if (!viewer.recording && recorder) finishRecording(false);
  });

  onMount(() => {
    const ctx = canvas.getContext("2d")!;
    const resize = () => {
      const dpr = window.devicePixelRatio || 1;
      canvas.width = Math.round(stage.clientWidth * dpr);
      canvas.height = Math.round(stage.clientHeight * dpr);
    };
    const observer = new ResizeObserver(resize);
    observer.observe(stage);
    resize();
    let frame = requestAnimationFrame(function tick(ts) {
      frame = requestAnimationFrame(tick);
      advance(ts);
      render(ctx);
    });
    return () => {
      cancelAnimationFrame(frame);
      observer.disconnect();
    };
  });
</script>

<div class="stage" class:half={viewer.view === "half"} bind:this={stage}>
  <!-- svelte-ignore a11y_click_events_have_key_events, a11y_no_noninteractive_element_interactions -->
  <canvas bind:this={canvas} aria-label="Animated court view of the selected possession. Click a player to follow his nearest opponent."
          class:pointer={pointer} class:grab={grab} class:grabbing={moveView.dragging != null} onclick={onClick}
          onpointerdown={onPointerDown} onpointermove={onPointerMove} onpointerup={onPointerUp} onpointercancel={onPointerUp}
          onmouseleave={() => { pointer = false; grab = false; }}></canvas>
  <Annotations {play} {seq} />
  {#if note}
    <div class="stage-note">{note}</div>
  {/if}
</div>
