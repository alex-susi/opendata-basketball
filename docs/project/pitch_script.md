# Pitch video script

Draft 2026-12-06 for the SkillCorner Analytics Cup 2.0 YouTube video.

- Length · 3 minutes at most, per the organizers' update the owner passed on 2026-12-06. Confirm on the submission portal before recording
- Sections follow the organizers' four points · what I did, why I chose the problem, how I solved it, implications and open-source potential
- Voice · Alex presents and voices it (a competition rule)
- Pace · 426 spoken words, about 2:50 at 150 words a minute. Section times assume that pace
- Numbers · all from `README.md` (live model, release `live_2026-12-05_prior`) and the 2026-12-06 Move Players check. Change the README first if a number changes
- Screen captures · all from the live site (`https://alex-susi.github.io/opendata-basketball/`)

## 0:00–0:23 · What I did

On screen

- Play Viewer on a ball screen, paused about 1 s before the screen, the Screen Coverage Prediction card visible
- Text overlay "Over + Show and Over + Drop · 67% of Ball Screens"

Voiceover

> Two out of three ball screens in these ten Liga ACB games are defended with the ballhandler's defender going over. So a scout who always says "over" is right two times in three.
>
> I built a model to beat that before the screen is set. It predicts the pick-and-roll coverage frame by frame as the play develops.

## 0:23–0:50 · Why I chose it

On screen

- Same play running at normal speed through the screen
- Overlay of the three counters as they come up · pull-up vs drop, short roll vs show, mismatch vs switch

Voiceover

> This competition is about shot quality, and in the half court most shots start with a ball screen, about 150 a game here.
>
> The coverage decides which shot the ballhandler gets. The pull-up against drop, the short roll against a show, the mismatch against a switch. He has about a second to recognize it, so I wanted to measure how early it can be predicted.

## 0:50–1:55 · How I solved it

On screen

- 0:50 · the five coverages as a simple legend over a still of the court
- 1:05 · the README's Example Play figure, then the same play on the site with the card's bars moving
- 1:35 · Results table from the README, live transformer and logistic baseline rows highlighted

Voiceover

> SkillCorner labels each screen with one of five coverages. Over with show or drop, under with show or drop, or a switch. I used the 1,463 screens with all four screen players tracked.
>
> The model is a transformer. It takes the last 0.8 seconds of all ten players' movement, and every 0.04 seconds it outputs a probability for each coverage, from 2 seconds before the screen to 1.5 seconds after. Every input is past-only, no input contains the time of the screen, and each game is predicted by a model trained without it.
>
> Here, Jefferson guards Marcos. He climbs above the level early, so over with drop is on top before the screen. He slides under, and under with drop, the recorded coverage, reaches 83% at the screen.
>
> Against a one-moment logistic regression, log loss is 0.104 lower, and lower in all ten held-out games. At the screen, the top coverage is right 70% of the time, against 64% for the baseline.

## 1:55–2:15 · What I learned

On screen

- Key Findings 2 and 6 from the README as two short text cards
- A switch on the site, paused at the hand-over

Voiceover

> Two results surprised me. The movement history adds only 0.007, so most of the gain comes from where players stand at a single moment. Switches are hard. Recall is 26%, because a switch looks like over until the defenders hand off, most of a second after the screen.

## 2:15–2:50 · Implications and open-source potential

On screen

- 2:15 · Move Players switch on, dragging #35 Hankins (screener's defender) about 8 ft toward the rim on possession 114243-1-1, Show 49% → Drop 69% (+28)
- 2:30 · the Scout tab with a defense filtered, then `screen_coverage/01_scripts/` in the repository

Voiceover

> The model also runs in the browser. Drag the screener's defender 8 feet toward the rim and his prediction moves from show to drop. A coach can use that to teach a defender to disguise his coverage, or a ballhandler to read it sooner.
>
> The R code is open source, from SkillCorner's raw files to the site. The same pipeline fits handoffs, off-ball screens or another league's tracking. Next, I'd predict the screen itself and link each coverage to the points that followed.

## 2:50–2:58 · Close

On screen

- Repository and site links, name

Voiceover

> The site, code and write-up are linked below. Thanks for watching.

## Before recording

- Time a read-aloud. If it runs past 2:55, cut the Example Play paragraph first and let the figure carry it
- Pronounce · Liga ACB "LEE-gah ah-seh-BEH" or "A-C-B" (pick one and keep it)
- Overlays use title case and the same coverage names as the site (Over + Show, Over + Drop, Under + Drop, Under + Show, Switch)
- The YouTube description links the repository and the site and credits SkillCorner's open data
