# Screen coverage product · first task and play review

Coverage product plan, Phase 3. Written 2026-11-21. Provisional until the owner's play review is done.

## First useful task

- **User** · a coach or scout reviewing film of an on-ball screen
- **Question** · before the screen is used, which coverage are the two screen defenders likely to play, and how sure is the read
- **Workflow** · open a possession, pick the screen, pause before the pick marker, read the forecast, step or play through, then reveal the recorded coverage
- **What the forecast is** · the live model's probability of the screen's single recorded coverage (five coverages), from tracking up to the current frame
- **What it is not** · a label for every moment of the play. A switch can be favored while the screener's defender is still holding at the level
- **Recorded coverage** · SkillCorner's label for the whole screen, written after the play, hidden until the user reveals it

## Provisional timing criteria

The play review replaces these with measured intervals.

| Term | Provisional definition |
| --- | --- |
| Pick marker | `picks.frame`, the data's reference frame for the screen. Not proven contact |
| Before pick marker | Any frame from −2 s up to the pick marker |
| Play unfolding | The pick marker to +1 s |
| Outside prediction range | Outside −2 s to +1 s. The panel says so and shows no forecast |
| Screen being read | The pinned screen, or else the earliest screen whose −2 s to +1 s window holds the frame |
| Favored | The leading coverage has at least 45% and leads the next by at least 10 points. Otherwise "No clear favorite" |
| Pause points | −2.0, −1.5, −1.0 and −0.5 s before the pick marker. No single best pause point is claimed |

- The 45% and 10-point rule is a display choice. Phase 5 sets it on validation games only
- The earliest-window rule keeps one screen's read through a re-screen until its window ends. The panel names the other screen and offers to switch to it
- Probabilities are the exported whole percents. A higher-precision export belongs to the Phase 7 export contract

## Evaluation decisions

Set by the owner on 2026-11-27, before Phase 5 and before any model was scored on them.

- **Primary score** · the main curve (`R/window_weights.R`, set 2026-11-15 from tracking and event timing). Weight builds from −1.8 s, is full from −0.9 s to +0.24 s and is gone by +0.5 s
  - The Pass 1 review agrees with it. The forecast helped from about −0.3 s and the handler's decision closed at a median +0.54 s
  - Two secondary scores are always reported next to it. An even weight from −1 s to the pick marker, and an even weight from −0.3 s to +0.54 s (the review's useful stretch)
  - Every comparison uses the same pick markers, windows and rows. Phase 4 showed a 0.08 s marker shift moves the score by about 0.025
- **Forecast helpful from** · worked out the same way for every screen
  - The first frame where the recorded coverage is the card's clear favorite and stays the clear favorite until the handler's decision closes
  - Clear favorite is the card's display rule (45% and a 10-point lead now, the value Phase 5 sets on validation games)
  - The decision closes at the reviewer's "Decision open until" stamp on reviewed plays and at +0.5 s on the rest
  - A screen whose forecast never gets there has no helpful-from time
  - Leans that come from who is in the screen count. A switch favored early because no big is in the screen is still a forecast a coach could use
  - Phase 5 also reports how many helpful-from times come before the handler and screener are within 15 ft, split by whether a big is in the screen, so leans from personnel stay visible
  - The owner's Pass 1 stamps (28 plays) check the rule. That check waits until Pass 2 is done

## Evaluation policy

Frozen 2026-11-27, before any model was scored on the episode rows. Used by `40_evaluate_horizons.R` for the live model, the logistic baseline and every Phase 6 candidate.

- **Rows** · the eligible rows of episode rules version 2 (`R/episode_eligibility.R`). −2 s to +1.5 s, all 1,496 five-coverage screens, each row a pick id and a frame
  - Each screen's frames are averaged first (with the score's weights over its eligible rows), then screens count equally
  - A screen with no eligible row inside a score's window is left out of that score and counted
  - The old cohort (1,463 screens, −2 s to +1 s) keeps its main, narrow and flat scores for reproducing past results
- **Scores** · lower is better
  - Primary · joint log loss on the main curve
  - Secondary · joint log loss even from −1 s to just before the pick marker, and even from −0.28 s to +0.52 s (frames −7 to +13)
  - Each defender's log loss (over, under or switch · show, drop or switch) and the switch-or-not log loss, on the main curve
  - Brier score on the main curve
  - References · an even split (1.609) and the defense's coverages so far tonight
- **Horizons** · −0.8, −0.4, 0, +0.4, +0.8, +1.2 and +1.52 s
  - Each reports screens, coverage mix, log loss and how often the top coverage is right
  - Time-specific (every screen eligible then) and common cohort (screens eligible at every horizon from −0.8 to +0.8 s). A later horizon has fewer screens and another coverage mix, so its drop in loss is no proof the model improved
- **Calibration** · the top coverage's stated chance against how often it was right, in 10-point bins, for −2 to −1 s, −1 s to the marker, the marker to +0.5 s and +0.5 to +1.5 s. Expected calibration error weighted by frames
- **Uncertainty** · every model difference is paired by screen, with a 95% interval from resampling whole games (2,000 draws, seed 1) and the number of games that got worse. Frames are never treated as independent plays
- **Clear favorite** · chosen for each game from the other nine games' held-out forecasts, so the scored game never helps choose it
  - Candidates · leader at 35, 40, 45, 50, 55 or 60% and a lead of 0, 5, 10, 15 or 20 points
  - Pick · among rules whose favorite is right at least 75% of the time on main-curve frames, the one that names a favorite on the most main-curve frames. Ties go to the stricter rule. If none reaches 75%, the strictest rule
  - The card's current 45% and 10 points is reported beside it
- **Forecast helpful from** · the rule in Evaluation decisions, using each game's chosen clear-favorite rule. The decision closes at +0.5 s, or at the screen's stop when that comes first
  - Reports · share of screens with a helpful-from time, its median, share by −0.9 s and by the marker, by coverage
  - Personnel · how many come before the handler and screener are within 15 ft (`37_audit_timing.R`), split by whether any of the four screen players is a big in that game's groups
- **Switch alert** · P(switch) at or above a threshold for 0.2 s straight, firing at the end of that run, from −2 s on
  - The threshold is chosen for each game from the other nine games' held-out forecasts, at the rule where 10% of non-switch screens get an alert by +0.5 s. A 20% point is reported too
  - Reports · switches alerted by the marker, by +0.5 s and by +1.5 s, false alerts, the median first alert, switches never alerted
  - The first alert is compared with the matchups table's hand-over (both sides) as a separate clock. An early alert is a forecast, not proof the defenders have exchanged
- **Waits for Pass 2** · every diagnostic that uses the play review (the helpful-from check against the stamps and errors by reviewed pattern)
- **What earns a Phase 6 promotion**, all of these
  1. The primary score improves with its 95% interval entirely below 0
  2. Better in at least 6 of the 10 games
  3. Neither secondary score gets worse
  4. Calibration error on the main curve rises by no more than 0.02
  5. Switches alerted by +0.5 s at the 10% false-alert point do not drop
  - A gain also has to be larger than what retraining the matched baseline with other random starts gives (Phase 5b)

## Usability task list

A reviewer should manage each without help.

1. Find a screen · open a possession and step through its screens with ‹ ›
2. Keep the screen · scrub back and forth and see the same screen stay selected (Pinned)
3. Pause before it · choose a pause point and press Go
4. Explain the forecast · say which coverage is favored, or that there is no clear favorite, and what each defender's numbers mean
5. Advance one step · press +0.2 s and say what changed in the forecast and on the court
6. Reveal · press Reveal recorded coverage and compare it with the forecast trace
7. Same on a phone · do 1–6 at 390 px wide, where the panel sits under the court

## Leakage checks in the viewer

In Predict mode a pick's recorded coverage is hidden at its source until revealed. Checked places:

- The Screen Coverage Read card (no automatic right or wrong marks)
- Screen tags on the court (Defensive Context)
- The trace panel's hover card for a pick
- Season and tracked points per pick against the coverage (hover card lines)
- The time trace stops at the current frame until reveal

Not covered by the hiding, because they show the present or the past only:

- Matchup lines and switch marks (SW) drawn at the current frame
- Model attention, which is a model output

## Play review

- **Sample** · 50 screens from `screen_coverage/01_scripts/35_review_sample.R`, drawn before looking at any prediction
  - Switches split by when the matchups table hands the handler to the screener's defender (early, late, none by +3 s)
  - The four other coverages, each with some temporary-show or help controls
  - 5 screens outside the five coverages (4 ice, 1 blitz) and 3 left out for incomplete tracking
  - Hard cases drawn more often · 14 re-screens, 7 closest approaches at the search edge, 2 low-quality chances
  - 12 cases marked for the blind repeat (Pass 2)
  - A sample for diagnosis. It says nothing about how common anything is
- **Do not open** `screen_coverage/03_outputs/product_review/review_sample_strata.csv` before reviewing (it lists each case's coverage)
- **Open the panel** · the play viewer with `?review` in the address, for example `http://localhost:5173/?review`
- **Per case**
  1. Open case · loads the possession, pins the screen, pauses 2 s before the pick marker
     - The panel names the case's screen (screen N of M, handler, screener, pick marker time). Other screens in the possession are context only
     - If the card's ‹ › moves to another screen, the panel warns and offers to pin the case's screen again
  2. Blind stage · the forecast and the recorded coverage stay hidden. Click a moment's name to stamp the frame on the court. None means it did not happen in the clip, ? marks an unsure stamp, a blank stays not recorded
  3. Pick what the defenders and the handler did, add notes, then Finish blind stage
  4. After reveal · the forecast trace and the recorded coverage show. Stamp when the forecast would have helped and judge it
  5. Done
- **Save** · answers stay in the browser. Export CSV and save it as `screen_coverage/03_outputs/product_review/review_cases.csv`
- **Pass 2** · a few days later, switch to Pass 2 and review the 12 marked cases again without looking at Pass 1
- **Pass 1 findings** · `docs/project/coverage_review_findings.md` (2026-11-23). The measured intervals there replace the provisional timing criteria above once Phase 4 adopts them
- **Label question** · reworded 2026-11-23 to "Recorded coverage matches the play", judging SkillCorner's label against the court only. Pass 1 answers were often about the forecast, so its findings use the blind answers instead

### Moments stamped

| Moment | Meaning |
| --- | --- |
| Approach starts | Handler and screener start coming together |
| Screen engaged | The screen is plausibly being used |
| First readable sign | The first moment you could tell how the defense is playing the screen · the screener's defender dropping low, holding at the level or showing high, the ball handler's defender starting over or under, or the two defenders starting to swap. About the defense only. The handler's movement counts only where it shows you the defense's choice |
| Coverage clear | The coverage is clear and stays clear |
| Pressure starts / ends | The screener's defender steps toward the handler, then stops |
| Return to screener | The screener's defender moves back toward the screener |
| Exchange done | Both defenders have taken the other's man |
| Decision open until | The last moment the handler could still make the choice picked under User decision and have it work (examples under User decision below). A forecast helps only if it arrives before this. If the choice is gone before the defense is readable, say so in the notes |
| Handler's touch ends | Pass, shot or turnover by the handler |
| New action | A new screen, dead ball or possession change |
| Forecast helpful from | After reveal · the first moment the forecast would have helped |

### Choices recorded

- Screener's defender depth · low, at level, high, unclear
- Ball defender's route · over, under, not engaged, unclear
- Each side of an exchange · yes, no, unclear
- Tracking, roles, review confidence
- After reveal · whether the recorded coverage matches, whether the forecast misled, how useful it was
- The four below have an explanation for each option

#### Pattern

What the two screen defenders did, in order. A review tag for finding and grouping plays. It never becomes a model class.

| Option | Meaning |
| --- | --- |
| pressure return | The screener's defender steps up toward the handler (a show or hedge) to slow him, then goes back to the screener once the ball handler's defender recovers. No exchange |
| containment return | The screener's defender stays back or at the screen's level and contains the handler without stepping up (drop or flat), then goes back to the screener |
| pressure exchange | The screener's defender steps up to the handler and stays with him, and the ball handler's defender takes the screener. A switch that starts with pressure |
| at level emergency exchange | The screener's defender holds at the level as if to contain, then late in the play the two defenders swap (the video's emergency switch, 9:17–9:42) |
| denial countered | The defense tries to keep the handler off the screen (sideline or middle denial, below) and the handler gets round it anyway |
| other | A sequence none of these fit. Describe it in the notes. A plain switch at the screen with no pressure or hold first goes here for now |
| unclear | The tracking does not show it well enough |

#### Defensive denial

Did the defense try to keep the handler from using the screen?

| Option | Meaning |
| --- | --- |
| none | The defense lets the handler come off the screen |
| sideline (ice-like) | The ball handler's defender jumps to the screen side and pushes the handler toward the sideline, away from the screen, with the screener's defender waiting below. Usually on the wing |
| middle (weak-like) | The same push in the middle of the floor. The data has no handedness, so this records the direction forced, never weak-hand intent |
| trap | Both defenders go to the ball (a blitz or double team) |
| unclear | Cannot tell |

#### Handler's answer

What the handler did, recorded apart from what the defense tried. A handler beating a denial does not change what the defense attempted.

| Option | Meaning |
| --- | --- |
| used screen | Comes off the screen the way it was set |
| rejected | Goes away from the screen before reaching it |
| snaked | Comes off the screen, then cuts back across the screener's defender |
| split | Dribbles between the two screen defenders |
| reached middle | Gets to the middle of the floor despite a denial |
| passed early | Gives the ball up before using the screen |
| other | Anything else. Describe it in the notes |
| unclear | Cannot tell |

#### User decision

The main choice the handler faces on this screen. The Decision open until stamp is its deadline.

| Option | Meaning | Decision open until is |
| --- | --- | --- |
| use or reject the screen | Go off the screen or away from it | The last moment he could still go away, before he is committed to coming off it |
| attack the screener's defender | Go at the big when he is caught high, switched onto the handler or out of position (drive, pull-up, isolation) | The last moment the big is still exposed, before he recovers or help arrives |
| find the roller or popper | Pass to the screener rolling or popping while his defender is pulled away | The last moment the pass is still open, before help or the screener's defender gets back |
| reset | Pull the ball out and start again | The last moment a reset is still the better play |
| other | Anything else. Describe it in the notes | As described in the notes |

#### Coverage still matters after a pass

When the handler gives the ball up, is the defense still dealing with this screen's coverage? This decides where the read for this screen should stop (a Phase 4 rule). Right now it runs to +1 s after the pick marker whatever happens.

| Option | Meaning |
| --- | --- |
| yes | The pass plays off the coverage. A pass to the roller, a pass to the popper the show left open, or a switch mismatch still being attacked after the ball moves |
| no | The pass starts a new action and this screen's coverage no longer matters |
| no pass | The handler kept the ball through the play (shot, turnover, still dribbling) |
| unclear | Cannot tell |

### Not observable in this tracking

- Hand contact, body facing, collisions and verbal calls. Leave them to the notes as what film would show, and never infer them from positions
