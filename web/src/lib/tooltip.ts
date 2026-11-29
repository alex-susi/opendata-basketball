// The site's hover tips: every element's `title` shown in a narrow card that wraps (TIP_W wide at most), in place of
// the browser's own tooltip, which cannot be styled and runs as wide as the window (owner, 2026-11-28). While the
// pointer is over an element its title moves to data-tip, so the browser shows nothing; it goes back on leave, so the
// markup and screen readers keep it. The card follows the page's theme (app.css, .hover-tip).

import { toPage } from "./fit.svelte";

const DELAY = 350;   // ms before the tip shows, about the browser's own
const GAP = 14;      // px between the pointer and the tip

let tip: HTMLDivElement | null = null;
let owner: Element | null = null;
let timer = 0;
let at = { x: 0, y: 0 };

function place(): void {
  if (!tip) return;
  const w = toPage(window.innerWidth), h = toPage(window.innerHeight);
  const r = tip.getBoundingClientRect();
  const tw = toPage(r.width), th = toPage(r.height);
  let x = at.x + GAP, y = at.y + GAP;
  if (x + tw > w - 6) x = Math.max(6, at.x - GAP - tw);
  if (y + th > h - 6) y = Math.max(6, at.y - GAP - th);
  tip.style.left = `${x}px`;
  tip.style.top = `${y}px`;
}

function hide(): void {
  clearTimeout(timer);
  if (owner) {
    const t = owner.getAttribute("data-tip");
    // Put the title back, unless the page has set a new one meanwhile.
    if (t != null) { if (!owner.hasAttribute("title")) owner.setAttribute("title", t); owner.removeAttribute("data-tip"); }
  }
  owner = null;
  if (tip) tip.hidden = true;
}

function over(ev: MouseEvent): void {
  // The nearest element with a tip; the current owner's has moved to data-tip, so moving onto its children keeps it.
  const el = (ev.target as Element | null)?.closest?.("[title], [data-tip]") ?? null;
  if (el === owner || (!el && !owner)) return;
  hide();
  const text = el?.getAttribute("title");
  if (!el || !text) return;
  owner = el;
  el.setAttribute("data-tip", text);
  el.removeAttribute("title");
  timer = window.setTimeout(() => {
    if (owner !== el) return;
    tip ??= Object.assign(document.body.appendChild(document.createElement("div")), { className: "hover-tip", hidden: true });
    tip.setAttribute("role", "tooltip");
    tip.textContent = text;
    tip.hidden = false;
    place();
  }, DELAY);
}

/** Show `title` attributes in the site's own narrow tip from now on. */
export function initTooltips(): void {
  document.addEventListener("mouseover", over);
  document.addEventListener("mousemove", (ev) => { at = { x: toPage(ev.clientX), y: toPage(ev.clientY) }; if (tip && !tip.hidden) place(); }, { passive: true });
  document.addEventListener("mouseout", (ev) => { if (owner && !owner.contains(ev.relatedTarget as Node | null)) hide(); });
  document.addEventListener("mousedown", hide, true);
  window.addEventListener("blur", hide);
}
