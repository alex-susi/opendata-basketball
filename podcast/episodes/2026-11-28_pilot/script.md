# Pilot (draft) — Forecast before the screen or recognize it after

- Status: draft. 8 of 12 turns rendered on 2026-11-28. Turns 8, 10, 11 and 12 not rendered (ElevenLabs free plan per-minute limit). Not assembled.
- Length: about 215 spoken words. Estimated 80–90 s at 145–155 words per minute. The rendered audio sets the real runtime.
- Content: a hypothetical possession. No project results are quoted.
- Listening references: not inspected. Claude could not play the YouTube or Spotify audio, so no pacing or vocal traits were taken from them.

## Voices

| Role | Library voice | voice_id | Why |
| --- | --- | --- | --- |
| HOST | Brian Scott - Conversational warmth | `nDMm8uCyjyUSJ3LIO1oD` | Mature, warm, grounded, dry humor in the library description |
| ANALYST | Todd - Clear, Engaging and Educational | `g14YnDYCsy3k7XLlcKlO` | Younger, lighter, clear, conversational explainer |

- Both are ElevenLabs library voices, not Voice Design voices. Neither is described as a clone of a named person.
- Voice Design was not used. Its tool needs the preview line from Alex and a pick among three previews before saving.

## Generation settings

- Tool: ElevenLabs hosted connection, `creative_generate_speech`, one call per turn. The connection has no multi-speaker dialogue tool.
- Model: `eleven_v4`, language English.
- voice_settings: none passed (defaults, stability 0.5). Delivery comes from audio tags, punctuation and capitals.
- Takes: 2 per turn (tool default). Turns 7 and 9 got 1 take each before the limit hit.
- Flow: `y5MT1XqHGspmfEn0V19m` ("Screen coverage podcast pilot 2026-11-28").

## Script

Audio tags in brackets are sent to the model and are not spoken.

| # | Speaker | Line | Node | Status |
| --- | --- | --- | --- | --- |
| 1 | HOST | [curious] Okay, picture it. Ball up top, the big man jogging out to set a ball screen. Before he gets there… can you tell me what the defense is going to do? | `ARDumY8e6i5d3KLOwbNQ` | 2 takes |
| 2 | ANALYST | Sometimes. [short pause] And that word, "before," is the whole question. | `nkAvsyFrmkXauF8fUYBM` | 2 takes |
| 3 | HOST | Why? His defender either drops or he doesn't. | `zVgcA85pG6omwslVpDtt` | 2 takes |
| 4 | ANALYST | Because there are two jobs hiding in there. Forecasting means calling the coverage a second before the screen, from where the defenders stand and how they're moving. Recognizing means calling it after. [excited] The big's already sitting back in drop, the guard's chasing over the top — at that point you're just reading the answer off the floor. | `kcd7Xy2dDw0tZjxOnHj5` | 2 takes |
| 5 | HOST | [skeptical] Then the second one's useless. If the defense already showed its hand, the point guard KNOWS. | `uP5QMHFf2rxoxujkQC3w` | 2 takes |
| 6 | ANALYST | Not useless. Recognizing gives you clean labels across a whole season of film. That's how a scout finds out whether a team switches when a guard sets the screen. | `YxW0sdiNJeobCZWO4QSs` | 2 takes |
| 7 | HOST | Fine, that's scouting. But it's not a forecast. | `5EwiWA8n1QsQDgrvR0oI` | 1 take |
| 8 | ANALYST | [pause] No. It isn't. And that's the trap — a model can look sharp half a second after the screen… and know very little a second before it. | — | not rendered |
| 9 | HOST | So which one do we grade? | `HgbwKjMy4hZpNTi0bQy1` | 1 take |
| 10 | ANALYST | Both. Separately. And we always say which moment a number comes from. | — | not rendered |
| 11 | HOST | Good. Because the handler only cares about the early one. | — | not rendered |
| 12 | ANALYST | [warmly] The coach cares about both. | — | not rendered |

## Remaining steps

1. Render turns 8, 10, 11 and 12 with the same voice IDs, model and flow, spaced out to stay under the per-minute limit.
2. Pick one take per turn.
3. Join the 12 takes in order with about 0.25 s of silence between turns (ElevenLabs sandbox ffmpeg), and export MP3.
4. Listen for speaker switches, "drop" and "ball screen" pronunciation, joins and the last line before accepting the pair for `podcast/show_bible.md`.
