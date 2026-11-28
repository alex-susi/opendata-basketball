# SkillCorner Podcast: Setup and Reusable Prompts

Updated November 28, 2026 with listening references and a workflow using the ElevenLabs connection in Claude.

Use Claude to research and write the conversation, then use the connected ElevenLabs tools to render the approved script with two consistent original voices. ElevenLabs Studio remains an option for editing and assembly. Start with one 18–22 minute introduction and follow it with 8–12 minute updates when the project has a material change. A weekly check can skip weeks without new findings.

The format uses two original fictional hosts: one asks direct basketball questions and presses for practical value; the other explains tactics, modeling, evidence, and limits. Aim for lively conversation, specific possessions, useful disagreement, and occasional dry humor.

## Listening references and voice direction

Alex supplied these references for the desired voices and cadence:

- https://www.youtube.com/watch?v=tssP_fIV6mI
- https://open.spotify.com/episode/2Ew4FQNenkd6RoxcrJI9nU
- https://www.youtube.com/watch?v=DSpJ0Y1eey8

Access note: this revision could retrieve the Spotify episode title but could not play the recordings or inspect their audio. The brief below is a proposed direction based on the requested basketball discussion format, not measured properties of those three recordings. A transcript can reveal wording and turn structure; it cannot establish pitch, timbre, pauses, or delivery.

Use the references to guide broad conversational qualities with two original voices. Do not clone the speakers, request a recognizable replica, reuse their signature phrases, or imply their participation.

| Element | HOST | ANALYST |
| --- | --- | --- |
| Voice brief | Adult male, warm middle register, conversational American English, relaxed and expressive. | Adult male, a distinct lighter register, clear consonants, thoughtful and conversational American English. |
| Delivery | Curious, opinionated, playful skepticism; emphasis changes with the question. | Precise and engaged; short hesitations before distinctions and energy when describing a possession. |
| Turns | Mainly short questions, occasional longer basketball argument. | Concise answers with room for a longer explanation when the concept needs it. |
| Interaction | Challenges the practical meaning of a result and follows up on the answer. | Answers the actual challenge, offers an example, and pushes back when needed. |
| Avoid | Announcer delivery, exaggerated accent, routine jokes, constant interruption. | Lecture voice, flat certainty, long paragraphs, automatic agreement. |

Keep the energy varied. Use pauses for thought and emphasis; do not sprinkle laughter or filler into every turn. A brief exchange can interrupt a longer explanation, but allow useful explanations to finish. Establish chemistry through questions and replies before adding audio effects.

Save the chosen voice IDs, supported model and delivery settings, pronunciation notes, and accepted sample in `podcast/show_bible.md`. Consistent IDs matter more than repeatedly asking for a similar-sounding voice.

## 1. Give Claude a reliable account of the project

For ongoing work in your repository, use Claude Code in `alex-susi/opendata-basketball`. For a file-based pilot, create a Claude Project and upload the current report, a concise project summary, and the results you want discussed.

Your supplied `screen_coverage_reads.html` describes the screen-coverage study, while `CLAUDE.html` contains broader repository guidance and candidate work. The supplied report describes ten tracked games, a model using movement history, linked coverage outputs, and evaluation holding out games. This document has not checked the current repository or reproduced its results. Ask Claude to establish the current version before it makes an episode.

Do not feed the entire raw tracking dataset into a podcast prompt. Use code, documentation, evaluation exports, and a few selected possession summaries. If Claude cannot inspect a clip, it should not describe the clip as if it watched it.

Create these five items in the repository:

| Path | Contents |
| --- | --- |
| `podcast/show_bible.md` | Host roles, audience, tone, recurring segments, and pronunciation notes. |
| `podcast/project_state.md` | Current question, data, implemented pipeline, verified findings, limitations, and source version. |
| `podcast/updates.md` | Dated changes, reasons, evidence paths, failed experiments, and open questions. |
| `podcast/episode_log.md` | Released episodes, their source commits, claims covered, corrections, and final artifact locations. |
| `podcast/episodes/` | A dated directory for each episode's brief, source list, fact check, script, and audio. |

Suggested files within an episode directory: `brief.md`, `sources.md`, `fact_check.md`, `script.md`, `show_notes.md`, and, after rendering, `episode.mp3`. These are proposed paths, not files already created in your repository.

## 2. Paste this one-time setup prompt into Claude Code

```text
Set up a recurring podcast workflow about this SkillCorner screen-coverage project.

First read the repository's current instructions and inspect the current screen-coverage code, report, evaluation outputs, and recent history. Locate files; do not assume old paths are current. Treat the supplied HTML guides as dated context. Identify which results and model version are actually supported now.

Create only these podcast materials: podcast/show_bible.md, podcast/project_state.md, podcast/updates.md, podcast/episode_log.md, and an initial directory under podcast/episodes/. Do not alter modeling code, raw data, or evaluation outputs, and do not run training for this task.

Show format:
- Two original fictional hosts named HOST and ANALYST.
- HOST is a knowledgeable basketball fan who asks pointed questions, challenges practical usefulness, and offers concrete basketball examples.
- ANALYST knows basketball tactics and statistics, explains assumptions plainly, and corrects overclaims.
- Both are intelligent. Neither serves only to agree or ask obvious questions.
- Use short exchanges, natural follow-up questions, a little dry humor, and disagreements that get resolved by evidence.
- The audience understands basketball and has some data-science knowledge. Explain new technical terms through the basketball problem.
- Focus on understanding and critique, not praise of the project's creator.

Grounding:
Separate implemented work, measured results, interpretations, and proposed next steps. A code change is not proof of improved performance. Use compatible held-out evaluation populations for numerical comparisons. If sources disagree, document the conflict and omit or qualify the disputed claim.

Record the source commit, branch, inspection date, relevant paths, evaluation split, sample definition, and any uncertainty about provenance. Identify missing outputs rather than inventing them. File timestamps and git messages alone do not establish that a model was evaluated.

Build project_state.md as a concise factual brief. Keep a separate list of proposed work. Initialize episode_log.md with no released episodes. Prepare an introduction episode brief, a source list, and an outline. Include outstanding factual questions before drafting the full script.

Return the exact files created, what you verified, and what still needs my input. Keep all outputs as drafts.
```

In Claude Projects instead of Claude Code, replace repository inspection with inspection of the uploaded files. Update the uploaded source brief whenever the project changes; an old upload is a fixed snapshot.

## 3. Write the first episode

Use an 18–22 minute introduction, roughly 2,600–3,200 spoken words at an estimated 140–150 words per minute. The rendered audio determines the actual runtime.

| Segment | Purpose |
| --- | --- |
| The basketball read | Explain what a handler wants to know before using a screen. |
| What the model sees | Cover tracking, the four screen roles, movement history, and coverage labels. |
| What was tested | Compare baselines and the current model; explain holding out games. |
| What the results support | Explain a few findings and one informative failure. |
| What comes next | Discuss a concrete coaching use, limits, and the next test. |

Paste this after reviewing the source brief:

```text
Write Episode 001 from the approved brief and current source list.

Follow podcast/show_bible.md. Target 18–22 minutes, with a word count and a rough runtime estimate. Use HOST: and ANALYST: speaker labels. Write for listening: short turns, spoken explanations, no dependence on charts, and no spoken file paths or citation markers.

Begin with a concrete question: can a ball handler recognize the coming screen coverage early enough to use that information? Describe hypothetical possessions as hypothetical. Describe actual possessions only when the supplied source supports them.

Explain the basketball problem, the tracking inputs, the model framework, the evaluation design, the main findings, and what a coach could reasonably do with the results. Explain why the simple baselines matter. Use only a few numerical results and explain their basketball meaning.

Keep these distinctions clear:
- Predicting the eventual coverage versus recognizing it after it has happened.
- Not providing screen timing versus already knowing which four players are involved.
- Attention weights versus evidence about which inputs improve held-out predictions.
- A model performance improvement versus proof that a player could react in time or that a tactic causes better outcomes.
- A result from ten games versus demonstrated performance on new teams or games.

Use the report's definitions for labels such as soft and show; explain how those terms relate to familiar coaching language. Do not invent coverage classes, model components, validation procedures, or features.

Have HOST challenge at least one strong claim. Have ANALYST explain one failure, negative experiment, or unresolved limitation. End with what the next experiment could settle.

Before finalizing, check each substantive claim against its source. Put that check in fact_check.md and keep source references out of the spoken script. Save script.md and show_notes.md in the episode directory. Mark unverified claims clearly and remove them from the final narration.
```

Review five things before generating audio:

1. Each result matches the correct model, sample, prediction window, and evaluation split.
2. Hypotheses and planned improvements do not sound like completed findings.
3. The hosts do not confuse retrospective screen labels with a working live screen detector.
4. No tactical conclusion exceeds the evidence; attention is not a causal explanation.
5. The conversation makes sense without seeing a dashboard, formula, or table.

## 4. Generate a short pilot through the ElevenLabs connection

The official hosted connection can expose speech generation and voice design directly in Claude. It uses the ElevenLabs account you connect through OAuth. Tool availability and permissions still need checking in the conversation where you will work. A connection in Claude chat should also be checked in Claude Code or a scheduled task before relying on it there.

First ask Claude to inspect the tools it actually has. A tool for managing real-time voice agents is different from a tool for rendering a scripted podcast. Do not create a voice agent merely to produce an audio file. Multi-speaker dialogue, audio assembly, and MP3 export should each be verified rather than assumed.

Paste this pilot prompt into Claude with ElevenLabs enabled:

```text
Use my connected ElevenLabs tools to make a 60–90 second pilot for the SkillCorner project podcast.

First inspect your available tools and report whether you can discover voices, design a voice, generate speech, generate multi-speaker dialogue, and return or export the resulting audio. Use the tools exposed in this conversation; do not assume API features are automatically exposed by the connection.

These are my listening references:
https://www.youtube.com/watch?v=tssP_fIV6mI
https://open.spotify.com/episode/2Ew4FQNenkd6RoxcrJI9nU
https://www.youtube.com/watch?v=DSpJ0Y1eey8

If you can actually inspect the recordings, summarize broad pacing and conversation traits that are useful for the pilot. If you cannot, say so and use the brief below. Do not infer vocal traits from a title or transcript.

Create two original hosts using suitable workspace/library voices or Voice Design if available. Use the references for broad conversational energy, not recognizable replicas of the speakers.

HOST: Adult male, warm middle register, conversational American English. Curious, opinionated, relaxed, with playful skepticism and varied emphasis. No announcer delivery.

ANALYST: Adult male, a clearly different lighter register, clear consonants, thoughtful and engaged. Precise without sounding like a lecturer. Be more animated when explaining a basketball possession.

Use short exchanges mixed with one longer answer. Include one substantive challenge and follow-up. Use pauses and restrained delivery cues supported by the actual model. Avoid constant laughter, exaggerated filler, signature phrases, and music.

Write an original pilot about this distinction: forecasting a defense before a screen versus recognizing the coverage after it develops. Use a hypothetical possession and do not invent measured project results.

Generate the pilot using the connected speech tools. If multi-speaker dialogue is available, use it. Otherwise generate the turns with fixed voice IDs and assemble them only if you have the required capability. If assembly is unavailable, return the labeled audio clips and explain the exact remaining step.

Return the playable audio or result link, the exact script, both voice IDs, the model and settings actually used, and a brief note on any missing capability. Do not substitute a real-time voice agent for an audio file. Generate only the pilot at this stage.
```

Listen for two distinct speakers, natural replies, intelligible technical terms, sensible pauses, and a complete ending. Change one aspect at a time: the voice choice, wording, pace, or delivery. After you choose the pair, save the fixed voice IDs in the show bible and reuse them across episodes.

### Render the full episode after choosing the voices

```text
Render the approved episode script using the saved HOST and ANALYST voice IDs from podcast/show_bible.md. Keep the wording and speaker mapping fixed. Use the saved pronunciation notes and supported delivery settings.

Use multi-speaker generation if exposed. Otherwise render turns with the correct voice IDs and assemble in order if supported. Follow the current tool/model input limits, split at dialogue boundaries when needed, and check the final line is present. Do not send an entire episode to a tool whose input limit is shorter than the script.

Return a draft audio file or playable result link plus the exact source script and generation details. If final assembly or MP3 export is unavailable, return the completed components and identify that remaining step. Do not publish the episode.
```

### Studio for editing or assembly

If a tool cannot complete the episode, use ElevenLabs Studio. Start an empty Audio project, import the checked script, assign the saved voices, and generate or assemble the conversation. Export MP3 when ready. The Generate a podcast / GenFM workflow writes a new script from source material, so use the prepared-script route when you want to preserve the checked wording.

Check pronunciation, spoken numbers, speaker switches, repeated passages, joins, and missing text. Voice selection alone does not establish cadence: the script, turn lengths, punctuation, pauses, and supported speech settings all affect the result.

### Quick alternative: NotebookLM Audio Overview

Upload the checked project brief and latest update to NotebookLM and choose a two-host Deep Dive. This creates a new discussion with less control over the exact script and persistent host choices. Use it if convenience matters more than a consistent original host pair.

## 5. Keep updates short and specific

Record a short update after a meaningful work session. Changes might include a new model, a corrected join, a failed ablation, a calibration result, an amended prediction endpoint, or a new dashboard interpretation.

Use this template in `podcast/updates.md`:

```markdown
### YYYY-MM-DD — Short description
Status: proposed / implemented / evaluated
Source commit and branch:
What changed:
Why it changed:
Evidence paths and evaluation run:
Comparison model and evaluation population:
What the result supports:
What remains uncertain:
Relevant possession or example:
Correction to an earlier episode, if any:
Next experiment:
```

A weekly episode can follow five segments: a 30–60 second recap, the main change, one concept explained through that change, one challenge or failure, and the next test. Target 8–12 minutes, approximately 1,200–1,700 spoken words. Shorten an episode if the evidence does not justify the length.

Paste this for later episodes:

```text
Prepare the next update episode using podcast/show_bible.md, podcast/project_state.md, podcast/updates.md, podcast/episode_log.md, and the current source outputs.

Use the last released episode's source commit and claim list as the comparison point. Check current evaluation files as well as git history. Prior transcripts show what listeners heard; they are not primary evidence that a claim was correct.

First identify material changes since that episode: new evaluated findings, a methodological change with a clear consequence, a useful negative experiment, or a correction. Formatting, dependency, and podcast-file edits alone do not justify a new episode.

If there is no material change, return a brief 'No episode this week' note with what you checked. If an output is missing or stale, report that rather than inventing a result.

If there is a material change, create the next dated episode directory and produce brief.md, sources.md, fact_check.md, script.md, and show_notes.md. Use the next unused episode number. Target 8–12 minutes with no more than a one-minute recap. Explain what changed, why it matters for basketball, what evidence supports it, what failed, and what remains uncertain.

Keep the same original hosts. Include one substantive challenge and one short question that invites me to predict or explain something before the answer. This should help me test my understanding as I listen.

Do not treat a new experiment as a comparable improvement if its sample, labels, feature timing, or evaluation procedure changed. Explain such changes before comparing results.

Mark the output as a draft. Do not mark the episode as released or advance the released-episode baseline. Do not alter the analysis or publish audio.
```

After you accept the script and check the rendered audio, update `episode_log.md` with the released episode number, title, source commit, claims covered, corrections, and audio location. This step gives the next episode a durable comparison point. Commit the source brief, update log, and released-episode ledger to the branch the scheduled task reads.

## 6. Schedule the check in Claude

Claude Code supports cloud scheduled tasks, formerly called routines. Use `/schedule` in Claude Code, or create a task at https://claude.ai/code/routines. Select the repository, name the branch to inspect in the prompt, then use the update prompt above as its task instructions. A sensible starting cadence is Friday at 9:07 a.m. America/New_York.

Suggested scheduling request:

```text
/schedule Every Friday at 9:07 AM America/New_York, check alex-susi/opendata-basketball for a material update since the last released episode recorded in podcast/episode_log.md. Use the recurring-update instructions saved in the repository. Prepare an 8–12 minute draft script, source list, fact check, and show notes if there is enough new material; otherwise return a brief no-update note. Inspect the branch I select during setup. Do not train models or modify the analysis. Return the draft files in the task output, and do not publish or mark an episode as released. Only render audio if I have enabled the ElevenLabs tools for this scheduled task and saved an instruction authorizing draft audio generation.
```

Save the recurring-update prompt somewhere the task can read, such as within `podcast/show_bible.md`, before you schedule it. In the setup dialog, confirm the task's time zone and repository access. Review the task page to check that the task exists and shows the intended next run.

Cloud runs can inspect pushed repository content. They cannot see uncommitted work on your laptop. Push the current brief and relevant evaluation summaries before the weekly check. If model outputs live outside GitHub, provide an accessible export or connected source instead of assuming the task can reach them.

If you prefer a file-based setup, Claude Cowork also supports scheduled tasks through Scheduled > New task. Give it a maintained source brief and update log. Reading a local computer folder can require the desktop app and computer to stay available; files and connectors available to the cloud avoid that dependency.

## 7. Add recurring audio after the pilot works

First prove that the same Claude workflow can read a current source brief, produce a checked script, use the saved voice IDs, and return a complete audio result. Then carry those instructions into the scheduled task and ensure its tools and source files are accessible. Installing a connection in one conversation does not prove it is enabled in every scheduled run.

Keep the project brief, voice IDs, episode ledger, and rendering instructions somewhere each run can read. Preserve the audio/result link together with the source commit and script. Only advance the released-episode baseline after you accept the completed episode. A failed render should not consume the episode's place in that ledger.

Add this to the scheduled task once you want it to render draft audio:

```text
After preparing and fact-checking a substantive update script, use the ElevenLabs tools enabled for this scheduled task to render draft audio with the saved HOST and ANALYST voice IDs. Follow the pilot's accepted delivery and pronunciation notes. Return the playable result or file with the script, source list, and generation details. Keep all outputs as drafts.

If the tool connection, source brief, saved voice IDs, or assembly capability is missing, return the completed script and the exact missing requirement. Do not substitute new voices or invent a successful render. If there is no substantive project update, skip audio generation.
```

If the hosted tools cannot finish unattended audio, implement a direct Text to Dialogue API renderer as an optional fallback. That separate implementation needs its own credentials, current model/input-limit checks, dialogue chunking where required, audio assembly, retries, and a retained output destination. The hosted OAuth connection by itself does not supply a general-purpose API key to a separate script.

Ask Claude to inspect current limits for the exact model and tool it uses. Do not carry a fixed character limit from an earlier model into every future generation.

## 8. Validate the recurring workflow

1. Run the scheduled task once on demand with a known substantive update; check its source comparison and draft.
2. Run it again without new material; it should skip a new episode rather than repeat the same update.
3. Include a proposed feature in the log; confirm the narration calls it proposed until evaluation supports a stronger claim.
4. Check the rendered audio for speaker consistency, pronunciation, missing text, and the last line; confirm both saved voice IDs match the accepted pilot.
5. Record the accepted episode and its source commit in the ledger; confirm the following run uses that entry as its baseline.

This kit provides instructions and prompts. It has not changed your repository, created a schedule, generated audio, or published an episode.

## Official references

- Claude Projects: https://support.claude.com/en/articles/9517075-what-are-projects
- Claude Code scheduled tasks: https://code.claude.com/docs/en/routines
- Introducing routines: https://claude.com/resources/articles/introducing-routines-in-claude-code
- Claude Cowork scheduled tasks: https://support.claude.com/en/articles/13854387-schedule-recurring-tasks-in-claude-cowork
- Cowork local-file access: https://support.claude.com/en/articles/15520349-use-claude-cowork-on-web-desktop-and-mobile
- ElevenLabs Studio: https://elevenlabs.io/docs/eleven-creative/products/studio
- Using a prepared script rather than GenFM: https://elevenlabs.io/docs/help-center/product/distribution-publishing/gen-fm/how-do-i-use-gen-fm
- ElevenLabs Text to Dialogue API: https://elevenlabs.io/docs/api-reference/text-to-dialogue/convert
- Google Audio Overviews: https://support.google.com/gemininotebook/answer/16212820


## Additional official references for the connected workflow

- ElevenLabs hosted connection: https://elevenlabs.io/docs/eleven-api/resources/mcp-server
- ElevenCreative tools and voice design: https://elevenlabs.io/docs/eleven-creative/mcp
- Text to Dialogue delivery and speaker voices: https://elevenlabs.io/docs/overview/capabilities/text-to-dialogue
- Voice Design: https://elevenlabs.io/docs/eleven-creative/voices/voice-design/
