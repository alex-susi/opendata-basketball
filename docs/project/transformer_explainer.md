# Transformers explained with basketball

Every structural part of a transformer, explained simply, tied to a ball screen, with examples of when to add, remove or change it. Written 2026-11-28.

- **How each part is laid out**
  - **Like you're 10** · the idea in kid terms
  - **On the court** · the basketball version
  - **In our model** · what the live screen coverage model (B2, release `live_2026-11-28_pairs`) does today
  - **When to change it** · examples of adding, removing or resizing it, and the basketball reason
- **Code** · `screen_coverage/01_scripts/R/seq_transformer.R` (the model) and `kickout_transformer/01_scripts/R/transformer.R` (one attention layer, written out step by step)
- **Companion page** · `docs/project/nfl_writeup_lessons.md` (what five NFL tracking models did)

## Key terms

| Term | Meaning |
| --- | --- |
| Token | One thing the model looks at. In our model, one player at one moment |
| Embedding | The list of numbers that describes a token inside the model |
| Width (`d_model`) | How many numbers are in that list. Ours is 32 |
| Attention | Each token takes a weighted average of what the other tokens say |
| Head | One separate attention pattern. Several heads run side by side |
| Layer | One round of attention plus a small private network for each token |
| Weights | The numbers the model learns in training. Ours has 45,795 |
| Logit | The raw score before it becomes a probability |
| Loss | The grade for a prediction. Lower is better |

## The whole model in one picture

A transformer runs like a film session. Every player brings a scouting card, the group talks in rounds, and a coach reads a few cards at the end and makes the call.

```
10 players × 9 moments (now, 0.2 s ago, … 1.6 s ago), 30 numbers each
        │  embedding · 30 numbers → 32-number card, plus a "when" tag and a "who" tag
        ▼
time layer (×1)      each player watches his own last 1.6 s, keeps his "now" card
        ▼
player layers (×2)   the ten "now" cards talk to each other, twice
        ▼
read-out             cards of the handler, screener and their two defenders, side by side, plus context numbers
        ▼
two linked heads     switch part (also reads the four players' position groups) and coverage part
        ▼
P(Over + Drop), P(Over + Show), P(Under + Drop), P(Under + Show), P(Switch)
```

## 1 · Tokens

What the model treats as one "thing" to look at.

- **Like you're 10** · tokens are the kids in the gym. The model can only think about kids who are in the gym
- **On the court** · a token is a player at a moment. Ten players on the floor, each seen at nine moments
- **In our model** · 90 tokens per prediction (10 players × 9 history steps). Rows 1–4 are always the handler, the screener and their two defenders. Rows 5–10 are the other six
- **When to change it**
  - **Add a ball token** when ball position matters apart from the handler, e.g. a pass fake or a pocket pass to the roller. Ball tracking is noisier, so check `predError` first
  - **Add a context token** (Source 1 in the NFL notes did this) so players can "hear" the game state during the talk, e.g. a late shot clock changing how hard the big shows
  - **Add a screen token** placed at the screen spot, which every player can measure himself against
  - **Drop the far weak-side players** only if a test shows they add nothing. Help defenders often decide show vs drop, so keep them by default

## 2 · Input features

The stat line on each card.

- **Like you're 10** · each kid's card lists where they stand, which way they run and how fast
- **On the court** · position, speed, distance to the screener and the hoop, how level a defender is with the ball
- **In our model** · 16 movement numbers per player per moment (`x`, `y`, position relative to the screener and the handler, distance to the hoop, level, velocity, speed, acceleration, turning angle, level speed, level hold, present). B2 adds 14 pair numbers on the two screen defenders' rows (distance, relative speed and closing speed to the handler and to the screener)
- **When to change it**
  - Add an input when it names something the model would struggle to work out alone. B2's closing speed is the example. It sharpened the read after the screen by a lot
  - Skip inputs the model can already build from what it has. The lane and timing experiments added nothing for this reason

## 3 · Embedding

Turning the stat line into the model's own language.

- **Like you're 10** · everyone rewrites their card in the same code so cards can be compared
- **On the court** · a scout turns raw numbers into a 32-line scouting card that means the same thing for every player
- **In our model** · one shared linear layer turns the 30 numbers into 32. Every player and every moment uses the same translator
- **When to change it**
  - **Wider cards (64 numbers)** hold more detail per player, at about four times the weights in each layer. Worth it with more screens or more tokens
  - **Separate translators** for movement and for fixed facts (Source 3 used one for each) help when the two kinds of input differ a lot, e.g. position group vs speed

## 4 · Position tags

Telling the model when and who.

- **Like you're 10** · a name tag says who you are, and a timestamp says when the photo was taken
- **On the court** · the "when" tag separates the player now from the same player 1.6 s ago. The "who" tag says handler, screener, handler's defender, screener's defender, other attacker or other defender
- **In our model**
  - A learned step tag for each of the 9 moments
  - A learned role tag with 6 values. The three other attackers share one tag and the three other defenders share another, so their order never matters (checked in Phase 6)
- **When to change it**
  - **Finer roles for the help defenders** (low man, nail, corner), set from positions at each moment. Help is where show vs drop gets decided
  - **Position groups (guard, wing, big)** as tags. Our personnel tests found they hurt the non-switch parts when given to the whole model, and helped switches when given to the switch part only. That is why they sit in the switch part today

## 5 · Attention

The core move. Every token listens to every other token and decides whom to trust most.

- **Like you're 10** · each kid holds up a question card, everyone else holds up a name card, and you listen most to the kids whose name card matches your question
- **On the court** · the screener's defender asks "where is the handler and how fast is he coming?" The handler's card answers loudest, the roller's next, and the weak-side corner barely registers
- **The three parts**
  - **Query** · what this player is looking for
  - **Key** · what this player offers when someone looks
  - **Value** · what this player hands over when listened to
- **The math** · score every pair (query · key), divide by √8, turn each player's scores into weights that sum to 1, then average everyone's values with those weights
- **In our model** · two kinds
  - Along time · each player looks back over his own 9 moments
  - Across players · the ten "now" cards look at each other
- **Interaction effects** · attention is where player-with-player effects come from. "The big's depth matters more when the handler is coming downhill" is a pair effect, and attention builds it directly

## 6 · Heads

Several attention patterns running side by side.

- **Like you're 10** · four helpers each watch one thing during the same play and report back
- **On the court** · one assistant tracks the handler–screener gap, one the roll, one the help side, one the guard's path around the screener
- **In our model** · 4 heads, each 8 numbers wide (32 ÷ 4)
- **When to change it**
  - **More, narrower heads (8 × 4)** when many simple relationships matter at once. Patrick Yam's rushing model used 32 heads and called them the key
  - **Fewer, wider heads (2 × 16)** when a few relationships need fine detail
  - Changing the head count at a fixed width keeps the weight count, so it is a cheap test

## 7 · Output mix

Combining the helpers' notes.

- **Like you're 10** · the coach reads all four helpers' notes and writes one summary
- **On the court** · the head coach turns separate film notes into one read
- **In our model** · one linear layer (32 → 32) after the heads are glued back together
- **When to change it** · rarely. It is standard and cheap

## 8 · Residual connection

Keep your own read and add the new notes on top.

- **Like you're 10** · after the group talk you keep your own notes and add what you heard. You never throw away your own notebook
- **On the court** · a defender keeps his own spot and speed, then adds what he learned about the screen
- **In our model** · after every attention part and every feed-forward part
- **When to change it** · keep it. Without it, stacked layers slowly forget where each player started and training stalls

## 9 · Layer norm

Keeping every card at the same volume.

- **Like you're 10** · everyone talks at the same volume so no loud kid drowns out the rest
- **On the court** · a big number such as distance in feet can't shout over a small one such as turning angle
- **In our model** · before each attention part and each feed-forward part ("pre-norm"), plus once before the read-out
- **When to change it** · rarely. Pre-norm is the common, steadier choice

## 10 · Feed-forward network

Each player thinks on his own after the group talk.

- **Like you're 10** · after the meeting, each kid sits quietly and works out what it all means for them
- **On the court** · the screener's defender combines "handler is fast" with "I'm 4 ft above the screen" into "I need to show now"
- **In our model** · per card, 32 → 64 → 32 with a ReLU in the middle
- **Interaction effects** · this is where effects within one player's card come from, e.g. speed × distance to the screener
- **When to change it**
  - **Wider middle (128)** for more of these combinations, at more weights
  - **Gated version (SwiGLU)**, used by Source 3, lets one part of the card switch another part on or off. Worth a test only after bigger wins

## 11 · Dropout

Practice with random teammates sitting out.

- **Like you're 10** · at practice the coach sends random kids to the bench so the team can't lean on one star
- **On the court** · the model learns several routes to the same read, so one noisy input can't fool it
- **In our model** · 0.2 in attention, the feed-forward parts and the heads
- **When to change it**
  - Keep it high with little data. We have 1,496 screens
  - Deep Snappers got away with 0.03, with explicit pair inputs and far more plays than we have. Lower it only with much more data
  - **Swap dropout** (swap a few inputs with another screen's) is a cousin worth testing

## 12 · Layers

How many rounds of talk.

- **Like you're 10** · in round 1 you learn about your friends. In round 2 you learn about your friends' friends
- **On the court**
  - Round 1 · the two-man game. The handler's defender reads the screener, the screener's defender reads the handler
  - Round 2 · help. The low man has bumped the roller, so the big can show
  - Round 3 · help the helper. Someone sinks to cover the low man's man
- **In our model** · 1 time layer and 2 player layers
- **Interaction effects** · one layer builds pair effects. Two layers build three-player effects (screener's defender × handler × low man). Each extra layer adds a step
- **When to change it**
  - **Add a third player layer** for coverages read from weak-side rotation, e.g. a blitz, where two defenders trap and a third rotates. Blitz sits outside our five today
  - **Remove one** if a target needs only the two-man game, e.g. predicting the big's depth at the screen
  - **Add a time layer** for actions that unfold in order, e.g. a snake or a re-screen, where what happened 1 s ago changes what the current movement means

## 13 · Time first or players first

Which kind of attention runs first.

- **Like you're 10** · watch each kid's own video first, then the team photo. Or look at the team photo at every moment, then flip through the photos
- **On the court** · time first follows each player's path, then compares players. Players first reads the court picture at each moment, then follows it
- **In our model** · time first. B5 tried players first and was dropped (no gain, 2.6× slower)
- **When to change it**
  - **Attend over all 90 tokens at once** only with much more data. It mixes time and players freely and costs the most
  - **A convolution in place of the time layer** reads short movement shapes (a plant step, a hip turn) from dense 25 fps frames cheaply. Source 3 did this. It fits the B_dense slot

## 14 · Masks

Rules about whom a token may listen to.

- **Like you're 10** · you can't ask a kid who isn't in the gym, and you can't peek at tomorrow's game
- **On the court**
  - A **padding mask** hides players who are off camera or missing
  - A **causal mask** stops a moment from seeing later moments
- **In our model**
  - No padding mask. A missing player is a row of zeros with `present` = 0 and still gets a small share of attention
  - No causal mask is needed. All 9 steps are at or before the prediction frame, and the past-only test checks it
- **When to change it**
  - **Add a padding mask** so missing players get no attention at all
  - **Add a causal mask** if steps after the prediction frame ever enter the history, e.g. for a forecast that updates through the screen

## 15 · Attention bias

Telling attention who is close before it starts.

- **Like you're 10** · you naturally listen more to the kid next to you
- **On the court** · the screener's defender should weigh the handler and the roller more than the weak-side corner, and closing speed should raise that weight
- **In our model** · B2 writes pair geometry into the two screen defenders' cards. It does not touch the attention scores
- **When to change it** · add a learned term from pair distance and closing speed to every pair's attention score. This reaches all ten players and lets help defenders count by closeness. The natural B2 follow-on

## 16 · Encoder, decoder and cross-attention

Two groups where one group asks and the other answers.

- **Like you're 10** · the class (encoder) talks among itself. Then the coach (decoder) asks the class specific questions
- **On the court** · after the players talk, a coach asks "how is the big playing this?" and listens to whoever knows
- **In our model** · encoder only. No decoder
- **When to change it** · Patrick Yam's rushing model let the rusher ask all 22 players in a decoder, which beat averaging. Our version would let the two screen defenders' parts each ask all ten players. The help side would then feed the read directly

## 17 · Read-out

How the many cards become one answer.

- **Like you're 10** · the coach either averages everyone's opinion, asks one kid, or listens to the kids who matter most
- **On the court** · the coverage belongs to the two screen defenders, so their cards (and the attackers they guard) matter most
- **Options**
  - **Average all cards** (mean pooling) · simple, blurs who did what
  - **A coach token** that sits in the meeting and collects what it needs · common in language models
  - **Attention pooling** · learned weights over cards
  - **Chosen cards** · read named players only
- **In our model** · chosen cards. The handler, screener and both defenders, side by side (4 × 32 numbers), plus 9 context numbers
- **When to change it** · add a coach token or the question-asking read-out from section 16 if help defenders matter beyond what the two player layers carry into the four cards

## 18 · Output heads

The final answer.

- **Like you're 10** · the last step turns the coach's thinking into a vote
- **On the court** · the coverage the two defenders play
- **In our model** · two linked parts, each a small network (inputs → 64 → scores)
  - **Switch part** · P(Switch), also reading the four screen players' position groups (12 numbers)
  - **Coverage part** · P(Under | No Switch) and P(Show | No Switch)
  - The five coverage probabilities come from multiplying these
- **When to change it**
  - **Split a part when it needs different inputs.** Position groups help switches and hurt drop vs show, so only the switch part reads them
  - **Merge or extend only with evidence.** B4 gave show its own number for over and for under. It added weights and no better reads and was dropped
  - **Extra heads for extra targets** (future depth, side of the screener). See section 21

## 19 · Context numbers

Game facts that belong to the screen as a whole.

- **Like you're 10** · the scoreboard and the clock
- **On the court** · time to the screen, the coverages this defense has shown earlier in the game, and how close the handler and screener are and have been
- **In our model** · 9 numbers joined at the read-out (time to the screen, five "coverages so far" shares, closeness, the closest handler–screener distance so far and the time since it)
- **When to change it** · move them into a context token (section 1) if they should change how players listen to each other, e.g. a defense that has switched all game watching the screen differently

## 20 · Loss

The grade for each prediction.

- **Like you're 10** · you lose points for being sure and wrong, and fewer for being unsure and wrong
- **On the court** · a forecast of 80% drop that turns out to be a show costs a lot. 40% drop costs less
- **In our model** · log loss of the recorded coverage. Training stops on the validation game's main-curve score, which weights moments by how useful they are to a coach
- **When to change it**
  - **Label smoothing** or lower weights for screens the play review flagged, when labels are shaky
  - **Class weights** to push rare coverages such as switch. This trades calibration for recall

## 21 · Extra training targets

Homework on top of the main test.

- **Like you're 10** · besides "who wins", you also guess the score at halftime. It makes you watch more closely
- **On the court** · besides the coverage, guess where the big will be 0.5 s from now
- **In our model** · none today
- **When to change it** · add targets such as the screener's defender's depth and the handler's defender's side of the screener at +0.5 s. Each frame then teaches the model something, which helps with only 1,496 labelled screens. They are training targets only, so the past-only rule still holds

## 22 · Training and ensembles

The practice plan around the model.

- **Like you're 10** · practice a little each day, stop when you stop improving, and ask several friends who practiced separately
- **In our model**
  - AdamW, learning rate 5e-4, weight decay 0.05, batch 128
  - 3 random moments per screen each epoch, up to 150 epochs, stop after 15 with no gain
  - 4 random starts averaged
- **When to change it**
  - **Weight averaging (EMA)** and **snapshot ensembles** lower the random-start noise (about 0.005) that sits close to many experiment effects
  - Train any comparison model the same way, so the gain comes from the change being tested

## Where interaction effects come from

Each part builds a different kind of "it depends".

| Part | Kind of effect | Basketball example |
| --- | --- | --- |
| Feed-forward | Within one player | Speed × distance to the screener, "about to get hit" |
| Attention, 1 layer | Between two players | The big's depth × the handler's speed downhill |
| Attention, 2+ layers | Among three or more | Big shows because the low man has bumped the roller |
| Time attention | Across moments | A defender who was level 1 s ago and is now dropping |
| Heads | Several pair effects at once | Gap, roll and help tracked side by side |
| Read-out network | Among the four screen players and context | The guard went over, and this team has switched all game |
| Split heads | Lets a part use its own inputs | Guard screener raises the switch chance only |

## Changes matched to basketball questions

| Basketball question | Change | Why it could help | Watch for |
| --- | --- | --- | --- |
| Does the help side decide show vs drop? | Question-asking read-out or a third player layer | The read can use the low man and nail directly | More weights on 1,496 screens |
| Who matters is mostly who is close | Attention bias from pair distance and closing speed | Closeness steers attention for all ten | Distances in feet vs standardised |
| Is the first switch sign a hip turn or a plant step? | Denser frames or a convolution time encoder | 0.2 s steps can miss quick changes | Tracking noise at 25 fps |
| Do snakes and re-screens fool the read? | A second time layer or longer history | Order of events changes their meaning | Earlier screens in the same chance |
| Do labels disagree with film? | Label smoothing or review weights | Shaky labels count less | Calibration shifts |
| Are reads unstable between random starts? | EMA and snapshot ensembles | Narrower noise makes comparisons fair | Apply to the baseline too |
| Is there too little to learn from? | Extra future-geometry targets | A lesson at every frame | Must stay out of the inputs |
