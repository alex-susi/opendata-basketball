# Screen coverage · answer-leak audit (Phase 7)

Audited 2026-11-28 against the coverage product plan's "Pause-and-reveal mode" section. The question for every surface of the site: can a user see the recorded coverage, or a forecast from a later moment, before they should?

## The rule the site follows

- The site runs in Full review (owner, 2026-11-24). The Screen Coverage Read card's Actual column reads TBD until the pick frame (`picks.frame`), then shows SkillCorner's recorded coverage
- I held every other surface of the play viewer to the same rule. A pick's recorded coverage shows nowhere before playback reaches its pick frame
- A forecast shows only for the current frame. Nothing in the viewer draws a forecast path ahead of the playback cursor
- The Scout tab is retrospective by design. It shows the recorded coverage and the forecast at any moment the user picks, and its "Show SkillCorner's recorded coverage" switch hides the recorded coverage everywhere on the tab

## Surfaces checked

| Surface | What it shows | Before the audit | Now |
| --- | --- | --- | --- |
| Coverage Read card · bars and Expected | Forecast at the current frame | Current frame only | Unchanged |
| Coverage Read card · Actual | Recorded coverage | TBD until the pick frame | Unchanged |
| Coverage Read card · "No forecast" reason | Why a screen has no forecast | Named ice or blitz before the pick frame (for example "Ice is outside the five coverages the model reads") | Stays general until the pick frame |
| Coverage Read card · "Forecast ended" | The stop's kind and time | Shown only once the stop has happened | Unchanged |
| Court screen tags (Defensive Context) | "Pick" and the coverage under it | Coverage drawn with the Pick tag 0.32 s before the pick frame | Coverage drawn from the pick frame. The Pick tag still comes 0.32 s early by design |
| Trace panel hover card for a pick | Each defender and his coverage | Recorded coverage for any pick on the timeline, including picks ahead of playback | "TBD" for a pick ahead of playback |
| Trace panel hover card · season table | "Season vs Switch" style rows | Chosen by the recorded coverage, ahead of playback too | "Season, All" until the pick frame |
| Court switch marks (SW) | A defender's matchup changed | Drawn only once the new matchup has started | Unchanged |
| Observed Cues card | Depth, distances, closing speeds | Current frame and the 0.4 s before it | Unchanged |
| Model Attention overlay | Attention at the current frame | Current frame only | Unchanged |
| Roll Lanes overlay (experiment) | Lane gaps and closing speeds | Current frame and the 0.2 s before it | Unchanged |
| Possession list and filters | Result, actions, players | No coverage anywhere | Unchanged |
| Scout tab, coverage shown | Recorded coverage, shares, filter | Deliberate, retrospective | Unchanged |
| Scout tab, coverage hidden | Forecast and context only | No filter, column or share reads the recorded coverage | Unchanged |
| Review panel (`?review`) | Blind stage, then reveal | Built for this in Phase 3 | Unchanged |
| Screen Coverage EDA and Model tabs | Season and model write-ups | Retrospective documents | Unchanged |

## What the fix does

- `guardRecordedCoverage()` in `web/src/lib/coverageView.svelte.ts` already made each pick's `covUse` / `covScr` answer only while the coverage may be shown. It now also waits for playback to reach the pick frame (`reachedPick()`). The court tags, the hover cards and the season rows all read those fields, so one change covers them
- `recordedPending()` tells the trace panel's hover card to write "TBD" for a pick ahead of playback, as the card does
- The card's "No forecast" reason reads the recorded coverage only from the pick frame on
- Three new tests pin the rule (`web/tests/coverage_view.test.ts`). In the browser at −0.20 s the court shows "Pick" with no coverage under it, and at +0.04 s the coverage tag appears beside the card's Actual column

## What to keep in mind

- The viewer still tells you a ball screen is coming. The card opens 2 s before the pick marker, the Pick tag shows 0.32 s early, and the trace panel's timeline lists every action of the possession. The model is never told when the screen comes, but a user is. That is the plan's chosen workflow (select a recorded screen, then watch it develop), so I kept it
- A screen's presence on the Scout tab says it holds one of the five coverages, since ice and blitz screens are left out of the table. With the recorded coverage hidden this gives away little, but it is not nothing
- Provider markings such as matchups and the pick frame itself may have been placed by SkillCorner with later frames in view. The viewer draws each at its own frame, but it cannot undo how the provider found it
- The site's data files are public, so anyone can read the recorded coverage from them. The plan treats this as a UI exercise to stop accidental exposure, and it doesn't need to be a secure test

## Fixed on the way

- Following a `#/play/<id>` link while another tab was open loaded the previously selected play. `openLinked()` in `web/src/App.svelte` now reads the link before switching tabs
