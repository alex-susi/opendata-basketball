# Lessons from five NFL Big Data Bowl write-ups

What five NFL tracking projects did, and what carries over to the screen coverage model. Read 2026-11-27, saved 2026-11-28.

- **Scope** · ideas only. No NFL code, data or fitted model enters this repository (CLAUDE.md keeps NFL and SkillCorner work apart). Credit any borrowed idea in the README
- **Model state when saved** · the live model is Phase 6's B2 (pair distances, release `live_2026-11-28_pairs`). B4 and B5 were run and dropped (`docs/project/coverage_experiments.md`)
- **Companion page** · `docs/project/transformer_explainer.md` explains every part of a transformer in basketball terms

## Sources

| No. | Write-up | Contest and result | Link |
| --- | --- | --- | --- |
| 1 | Path Against The Pass (Jack Sullivan, Shekhar Shah) | BDB 2026 Analytics · finalist, university track | [Kaggle](https://www.kaggle.com/competitions/nfl-big-data-bowl-2026-analytics/writeups/new-writeup-1765813974702) |
| 2 | Exposing Coverage Tells in the Presnap (Smit Bajaj, Vishakh Sandwar) | BDB 2025 Analytics · undergraduate track winner | [Kaggle](https://www.kaggle.com/code/smitbajaj/exposing-coverage-tells-in-the-presnap) |
| 3 | 1st Place Solution (ohkawa3) | BDB 2026 Prediction · 1st place. The page address still says "public-3rd" | [Kaggle](https://www.kaggle.com/competitions/nfl-big-data-bowl-2026-prediction/writeups/public-3rd-solution) |
| 4 | Deep Snappers (Max Jeblick, Ph0921) | BDB 2020 · 3rd private, 5th public | [Kaggle](https://www.kaggle.com/competitions/nfl-big-data-bowl-2020/writeups/deep-snappers-public-5th-place-solution-overview) |
| 5 | Transformer (Patrick Yam) | BDB 2020 · 2nd private, 3rd public | [Kaggle](https://www.kaggle.com/competitions/nfl-big-data-bowl-2020/writeups/deadline-fighter-2nd-private-lb-3rd-public-lb-solu) |

- Each page was read in full, comment threads included. Source 2 hides its code cells, which only draw figures. Source 5's sizes come from its architecture figure

## The five models next to ours

How each one handles time, player interaction and the final read.

| Model | Predicts | Time | Players | Width and heads | Read-out |
| --- | --- | --- | --- | --- | --- |
| 1 · Path Against The Pass | P(Catch) each frame | None | 3 layers over 3 tokens (receiver, defender, context) | Not given | Small network |
| 2 · Coverage Tells | P(Man) each frame | None, frames trained one at a time | 4 layers over 22 players | 2 heads | Pooling |
| 3 · BDB26 Prediction 1st | Every player's path for 48 frames | 7 convolution layers over 20 frames | 3 layers, absent players masked | 256 wide | A path decoder per player |
| 4 · Deep Snappers | Rushing yards distribution | None | Pair table through small blocks per side, then 2 layers over players | 32–48 wide, 1–2 heads | Rusher's row plus play facts |
| 5 · Patrick Yam | Rushing yards distribution | None, 1 s projections as inputs | 2 encoder layers, then 2 decoder layers asking from the rusher | 128 wide, 32 heads | Rusher's decoder output |
| **Ours (live B2)** | 5 coverages each frame | 1 attention layer over 9 steps 0.2 s apart | 2 layers over 10 players | 32 wide, 4 heads | 4 screen players' rows plus context, two linked heads |

## Why layer counts differ

Depth follows how many steps of reasoning the outcome needs, and how much data pays for it.

- **One attention layer is one round of every player checking every other player.** Two layers let a player learn about someone through a third player
- **Rushing yards need about two rounds.** The rusher, the nearest defenders, and whether blockers have engaged those defenders. Sources 4 and 5 both stop at two, and Deep Snappers found extra inputs fade once the geometry is in
- **Man vs zone before the snap needs more.** The read spans the whole defense. A safety rotating changes what a pressed corner means. Source 2 used 4 layers and had about 700k frames to pay for them
- **Three tokens leave little to route.** Source 1 stacks 3 layers over 3 tokens. Most of that depth likely fits noise, and it beat its plain baseline by 2 points of accuracy
- **Heads are relationships watched at once.** Source 5 used 32 narrow heads, about one per pair type, and called many heads "the key". Source 4 needed only 1–2 heads because pair distances were handed to the model as inputs
- **Time and interaction are separate jobs.** Source 3 spends cheap convolutions on short movement shapes and saves attention for who relates to whom
- **Data sets the budget.** Our 1,496 screens over 10 games are 10 to 100 times fewer than any of these. A shallow, narrow model is the right size. A bigger one needs more training signal first
- **The ball screen in two rounds**
  - Round 1 is the two-man game. The handler's defender against the screener (over or under), the screener's defender against the handler (drop or show)
  - Round 2 is help. The low man on the roller and the nail defender let the big show or push a switch
  - Two player layers fit this. A third would pay off only for coverages read from weak-side rotation, such as a blitz, which is outside our five

## 1 · Path Against The Pass

How much catch probability does a defender give up by taking a curved path to the ball?

- **Sample** · the targeted defender on throws with at least 4 yards of separation at release, about 47k frames, split 80/10/10 by play, scaler fit on the training plays only
- **Counterfactual path** · a straight line from the defender to where the ball lands, at his real speed each frame. Each frame's step length is turned toward the landing spot
- **Path gap** · Fréchet distance between the real path and the straight one
- **Inputs** · receiver positions, defender positions and a context tensor with a man-coverage flag and nflfastR's expected completion rate
- **Model** · 3 tokens (receiver, defender, context) in a 3-layer encoder used to mix the three, then a small network
- **Result** · 80.3% accuracy on each play's last frame, against a 74% base rate and 78% for nflfastR
- **Player score** · completion probability added, P(Catch | Real Path) − P(Catch | Straight Path) averaged over frames. A mixed model with a random intercept per defender (fixed effects for coverage, pass length, play action, frames) turns it into a season score
- **Weak spots**
  - The model never saw straight-line paths, so P(Catch | Straight Path) is extrapolation
  - Vonn Bell beat the straight path on one of their own plays. The shortest line is a geometric ideal, and the best line to the ball can differ
  - Accuracy is the only score. No log loss or calibration

**What we can use**

- **Defender scores with shrinkage.** Our "forecast helpful from" time works as a tell time for each defender. Fit it with a random intercept per defender and fixed effects for coverage, big in the screen and screen spot. Ten games give few screens per defender, so raw averages are mostly noise
- **What-if replays that stay close to real plays.** Replay the screener's defender at his own earlier depth and show how much the forecast moves. Small, realistic shifts stay inside what the model has seen
- **Path quality as a display stat.** Compare the handler's defender's route around the screener with the shortest route back to the handler. It measures how well he fought over the screen. Keep it descriptive
- **A baseline as an input.** The logistic forecast fit inside each training fold could enter the context numbers. Doing so ends its use as an independent fair baseline for that model

## 2 · Exposing Coverage Tells in the Presnap

Which defenders give away man or zone before the snap, and how?

- **Data** · about 700k frames from weeks 1–8, each frame trained on its own, week 9 held out. 33% of frames mirrored, weighted toward the pre-snap. Every second frame kept. Runs dropped
- **Model** · 4 layers, 2 heads, inputs widened into embeddings, pooled into P(Man) per frame
- **Result** · 89% accuracy at best before the snap and 93% one second after. Frame-to-frame probabilities stay smooth though frames were trained one at a time
- **Digital whiteboard** · drag a defender and the probability moves. A nickel playing off moved P(Zone) from 39% to 60% with the outside corner still pressed
- **Finding tells**
  1. Leave-one-week-out predictions for every play
  2. Flag swings of at least 10 points within 0.5 s, about 3.5 times the median absolute deviation of pre-snap probabilities
  3. Credit the defender with the largest velocity in that half second. In a 10-play hand check this beat DBSCAN
- **Outputs** · tell sheets by alignment (middle linebacker, slot corner, outside corner, safety), and team heatmaps for plays with motion because those responses are shared by several defenders
- **Next steps they named** · Guided Grad-CAM adapted to transformers to light up the deciding interactions

**What we can use**

- **The same product shape.** A forecast that firms up before the decision, where the value is when the coverage gets given away and by whom
- **Our training already matches.** Random frames per screen each epoch and stopping on a time-weighted score do what their pre-snap weighting does. Random mirroring adds nothing for us because every screen is already turned so the screener sits on the y ≥ 0 side
- **Tell detection on our forecast**
  1. Flag swings in the five-coverage forecast with a threshold set from its spread before −1 s
  2. Credit with an occlusion test. Freeze one defender's last 0.4 s at his earlier spot, rerun, and see whose freeze removes the swing
  3. Check the credits against the Pass 1 review stamps
- **Phase 7 scouting tab** · a team tell sheet built from the leave-one-game-out forecasts, e.g. "their big is at the level 1 s before the screen on most shows"
- **Switches need a pair view.** A switch is two defenders trading assignments, so credit the pair

## 3 · BDB 2026 Prediction, 1st place

Where will every player be while the ball is in the air?

- **Movement inputs** · the 20 frames before the pass, 10 numbers per frame (position, orientation as sin and cos, velocity, position relative to the landing spot, position relative to the receiver)
- **Fixed inputs per player** · 12 numbers (role, frames to predict, frames started early, passer's spot, landing spot, own last spot)
- **Target** · movement from the player's last known spot
- **Time encoder** · depthwise convolutions with kernel 3, stacked 7 deep without padding, keeping only the last frame. The design leans on the latest frame
- **Player layers** · 3 transformer layers with a SwiGLU feed-forward and a mask for absent players
- **Decoder** · 256 → 1,536, reshaped to 48 frames, convolutions, then x, y and 4 extra outputs
- **Loss**
  - Gaussian NLL, where the model also predicts its own uncertainty and noisy samples count less. It beat SmoothL1. Frame weights did not help
  - Extra losses on predicted velocity and acceleration steadied training
- **Augmentation**
  - Random rotation on 50% of plays. Uniform 0–360° beat small angles because the target depends only on relative positions
  - Predicting from up to 20 frames before the pass, with a flag for how early. Cut overfitting and helped long throws
  - Flipping plays top to bottom
- **Training** · game-grouped 5-fold CV run three times, RAdam, a moving average of weights (EMA, 0.9995), 210 epochs
- **Ensemble** · over 100 models with the same architecture and varied features and splits, averaged

**What we can use**

- **Extra future targets.** Train the shared layers to also predict the screener's defender's depth and the handler's defender's side of the screener at +0.5 s. These are training targets only, never inputs, so the past-only test still holds. We have 1,496 coverage labels, and these targets exist at every frame
- **A convolution time encoder.** B5 (players first, then time) was dropped. A stack of kernel-3 convolutions over the full 25 fps history (40 frames, the same 1.6 s) in place of the time attention layer is the other way to change the time part. Without padding it ends on the current frame, so it is past-only by construction. This fits the B_dense slot
- **Skip big rotations.** Coverage depends on the sideline and baseline (ice, wing vs middle). Our mirroring already uses the one true symmetry. At most add small position noise scaled by `predError`
- **Noise-tolerant loss.** Coverage labels are sometimes shaky (Pass 1 review). Label smoothing or lower weights for screens the review flagged are the classification version of their loss
- **A mask for absent players.** Today an absent player is a row of zeros with `present` = 0, and he still receives attention. A mask removes him from every attention average
- **Weight averaging (EMA).** Random-start noise (about 0.005) is close to many experiment effects. EMA and snapshot ensembles narrow it. Apply them to the matched baseline as well

## 4 · Deep Snappers (BDB 2020)

How far will the rusher run, read from the geometry of all 22 players?

- **Origin** · borrowed from a molecule contest (predicting atom-pair properties). Very little feature engineering
- **Pair block** · a table of every player against every player (distance, velocity and acceleration differences, projected future distance, side). Each player's pair rows go through one of three small transformers (offense, defense, rusher), then get averaged
- **Player block** · the pair summary joined to each player's own inputs, then 2 layers
- **Read-out** · the rusher's row plus play facts into 2–5 linear layers
- **Masking impossible yards** · −100 or +100 added before the sigmoid where the yard line settles the answer. Gained about 0.0003 and steadied training
- **Validation** · time-based 5 folds. Long runs (15+ yards) had about 10 times the loss of short runs, which explained why folds varied
- **Training details** · MSE loss, batch 32, 5% swap dropout on some inputs from epoch 4, dropout 0.03. Pair distances left unscaled. Splitting the pair block by side helped
- **What did not help** · the previous play, rusher summaries, extra hand-made inputs, weighting long or short runs

**What we can use**

- **B2 is this idea, and it is live.** Two follow-ons from their design
  - Keep pair distances in raw feet
  - Feed pair geometry as an attention bias. Each pair's attention score gets a learned term from its distance and closing speed, which lets help defenders count by how close they are
- **Explain game-to-game score swings by coverage mix.** Split each held-out game's score by coverage in `by_game.csv`. That separates a switch-heavy game plan from a worse model
- **Swap dropout.** Swapping a few input values with another screen's values is a cheap guard against overfitting at our size
- **Their dead ends match ours.** The lane and timing experiments added nothing once positions and movement were in. Better training signal and structure are likelier wins than more hand-made channels

## 5 · Patrick Yam's transformer (BDB 2020)

The same rushing question, with a decoder that asks its questions from the rusher.

- **Data cleaning**
  - Speed replaced by 10 × distance per frame. A regression slope of 9.92 showed the supplied speed was a 0.1 s average. Gained 0.0002
  - 2017 acceleration replaced by the 2018 mean
  - 2017 orientation turned back by 90°
  - Public leaderboard 0.01294 → 0.01271 → 0.01253
- **36 inputs** · rank by distance to the rusher, team spread, velocity and acceleration relative to the rusher, positions projected 1 s ahead (`X + S × direction`). 0.5 s and 2 s were no better
- **Model**
  - One shared linear layer per player (36 → 128) with no order among players
  - 2 encoder layers, 32 heads, width 128, feed-forward 512, dropout 0.2
  - 2 decoder layers where the rusher's row asks and all 22 players answer. This beat attention pooling
  - 128 → 512 → 199, trained on 0.5 × cross-entropy + 0.5 × CRPS
- **Training** · RAdam with Lookahead, weight decay 0.1, batch 32, 30 epochs, learning rate alternating 8e-4 and 4e-4, snapshots kept at epochs 11, 13, … 29 and averaged
- **Validation** · 2017 always in training, 3 folds by week on 2018, scored on 2018 only, which tracked the leaderboard

**What we can use**

- **A question-asking read-out.** Today the head joins the four screen players' rows. Two learned queries could each look at all 10 players. One for the handler's defender part (over, under, switch) and one for the screener's defender part (drop, show). The low man and the nail defender would then feed the read directly
- **More, narrower heads.** 8 heads at width 32 keeps the weight count and lets each head follow one relationship
- **Projected pair gaps.** The handler's defender's gap to the screener 0.5 s ahead at current speeds. This differs from the time-to-screen projection already dropped. A B2R candidate
- **Audit supplied speed.** Compare SkillCorner's `speed` with our position-based derivatives, especially across extrapolated stretches (`isDetected` = 0)
- **Snapshot ensembles.** Extra ensemble members from each random start at no extra training cost
- **Skip their mixed loss.** CRPS suits ordered outcomes, and our two linked heads are yes-or-no parts

## Shortlist

Ranked by value for cost, given B2 is live and its weak spot is the earliest switch signals.

| Rank | Idea | Source | Targets |
| --- | --- | --- | --- |
| 1 | EMA weights and snapshot ensembles, on the matched baseline too | 3, 5 | Random-start noise in every comparison |
| 2 | Extra future-geometry targets (depth, side of the screener at +0.5 s) | 3 | Few labels, early reads |
| 3 | Question-asking read-out from the two screen defenders | 5 | Help defenders feeding the read, early switches |
| 4 | Pair geometry as an attention bias, raw feet | 4 | A B2 follow-on |
| 5 | Mask for absent players | 3 | Cleaner attention |
| 6 | Convolution time encoder on dense frames | 3 | The B_dense slot |
| 7 | Occlusion tells, team tell sheets, shrunk defender tell times | 1, 2 | Phase 7 scouting view |

- Every model run waits for the owner's go, one change at a time against the matched baseline
