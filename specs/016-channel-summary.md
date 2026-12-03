# SPEC 016 — One-line summary of a channel

Status: DONE, revision 4 (2026-12-03). Revision 4, at the owner's request: when a channel runs
long, the few-minute parts go under hourly summaries, then 4-hour blocks, up to one summary per
day, and the children fold away automatically once their parent entry exists. Revision 3, at the
owner's request: newest first, 1-3 sentences, a story of a set of messages rather than who said
what. Revision 1 (one sentence per message, commit `80fe848`) was rejected by the owner as reading
like a second chat; they asked for paragraphs written after a few minutes of material. Earlier
choices kept: the right panel, channels only, Claude Haiku.
Depends on: SPEC 009 (channels), 011 (pins panel), 015 (invite).

## 1. TL;DR
In a channel, the right panel gets a **Summary** tab next to **Pinned**. It holds short paragraphs,
newest first; each one tells a few minutes of the discussion as a story of 1-3 sentences: what it
was about, where it went, what got settled or stayed open. Not who said what. When the channel
stretches on, the parts of a closed hour fold under an hour summary, those of a closed 4-hour
block under a 4-hour summary and those of a closed day under a day summary; folded entries are
collapsed under their parent. A paragraph is written once there is
material: about 3 minutes after the oldest message it will cover. Written paragraphs never change.

## 2. Abstract
A channel with two or three models grows fast. After a dozen statements it is hard to see the
course of the discussion, and coming back the next day means re-reading the thread. The Analyze
card (SPEC 009) gives one summary on demand. This is a running summary in prose instead.

One line per message (revision 1) only repeated the thread in short: "a second chat". Revision 2's
paragraphs reported who said what at length. A story of 1-3 sentences over several minutes of
discussion compresses it the way the owner wants.

Agentaro has no API key of its own, so a paragraph costs one Claude Code call (Haiku): about 5-10 s
and well under $0.01.

## 3. Objective
**Goals:**
- G1. **Data.** Table `summary_paragraphs` (conversation, content in Markdown, first and last
  message id). Revision 1's `messages.summary` column is removed.
- G2. **Material.** Finished (`ok`) messages after the last paragraph's last message: the owner's
  messages and the participants' statements, proposals, analyses and conclusions. System notes,
  commands, pending and queued messages are not material.
- G3. **When.** A paragraph is due `AGENTARO_SUMMARY_DELAY` seconds (default 180) after the oldest
  message it will cover. It covers everything finished by then. Triggers: the end of every race of
  a channel, the end of an Analyze card, and opening a channel (older channels catch up at once, in
  paragraphs of at most 20 messages). One paragraph is scheduled or written per channel at a time;
  when it is done, the next one is scheduled if material is left.
- G4. **Summarizer.** Claude Code (the `claude_code` CLI's command):
  `claude -p --model haiku --tools "" --no-session-persistence --output-format json`, in an empty
  directory outside every project (`<tmpdir>/agentaro-summaries`), so it reads no project CLAUDE.md
  or memory and writes nothing into a project. The prompt holds the messages with their authors
  ("You", "Codex", "Claude Code (analysis)") and the previous paragraph as context only. It asks for
  1-3 sentences telling the part as a whole as a short story (not message by message or participant
  by participant; a participant is named only when it changed the course), faithful, no own
  opinion, in the language
  most of the messages are written in, whatever other instructions say about language (in a test
  without that sentence Haiku followed the owner's global preference and wrote Polish summaries of
  English statements). `AGENTARO_SUMMARY_MODEL` overrides `haiku`.
- G5. **Failure.** Nothing is written; the next try waits the usual delay (no loop of failing
  calls). Errors go to the log.
- G6. **Panel.** In a channel the right panel is shown even with no pins. Tabs **Summary (n)** and
  **Pinned (n)**, remembered per browser; Text/Table and Copy all belong to Pinned. Paragraphs are
  newest first, with the note about waiting messages on top. Each paragraph
  has a small line with its time range and message range (`07:12–07:15 · #1170–#1173`) that jumps
  to its first message, then the text as Markdown. The note: "4 new messages — next
  paragraph at about 08:45, when there is more to summarize" (or "summarizing…"). New paragraphs
  arrive live (Turbo Stream replaces the panel). Pinning a block switches to Pinned.
- G7. **Single-model conversations** are unchanged: no Summary tab, no calls.

- G8. **Tree (revision 4).** Levels: part (a few minutes), hour, 4 hours (00-04, 04-08, ...), day,
  in the owner's time zone. A level is used once the channel spans more than its length (first to
  last message). A closed window of that level with at least two entries not yet folded gets a
  summary of 1-3 sentences written from those entries' stories (one Haiku call), and they are
  folded under it. A window with one entry is not folded; that entry waits for the next level.
  Lower levels fold first, so a closed day can hold 4-hour blocks, hours and parts. A part never
  crosses a full hour. A pass is due at the earliest of: the next part's due time, the end of the
  earliest window that can be folded. A job replaced by an earlier one does nothing.
  `summary_paragraphs` gets `level`, `parent_id`, `started_at`, `ended_at`.
- G9. **Panel tree.** Top level, newest first: folds and parts not folded. A fold shows
  "Day · Wed 2 Dec" / "4 hours · Wed 2 Dec, 16:00–20:00" / "Hour · ..." with its story and a
  collapsed "N entries" disclosure holding its entries, newest first, recursively.
- G11. **Language, decided in code.** Even with the "language of the messages" instruction, Haiku
  wrote 2 of ~80 entries of a Polish channel (#19) in English, which the owner
  reported. Now the code decides the language from the
  material (Polish by its diacritics, English when almost all letters are ASCII, otherwise left to
  the model) and puts "Write the story in Polish" last, after the material. An answer in another
  language is asked for once more; a second miss fails the pass, which is retried later.
- G12. **Long threads for Analyze and /conclude** (the owner pointed out that
  Analyze breaks down on a very long history). `Discussion::History.for_card`: a transcript of at most
  100,000 characters goes verbatim as before. A longer one goes as the Summary tree for the older
  part (an entry ending before the cut is used whole, one running past it is opened into its
  entries; statements no entry covers come as 240-character excerpts, at most 30,000 characters,
  the oldest left out with a note) plus the latest statements verbatim (about 60,000 characters).
  Entries carry their statement ranges, which the card can cite. #19: 272,000 characters before,
  66,000 after; a real Analyze run on it took 38 s and cited both single statements and ranges.
- G10. **Time zone.** The app now uses the machine's time zone (TZ, else /etc/localtime), not UTC:
  windows follow the owner's clock and every time in the UI is local. Tests stay in UTC.

**Out of scope:** a setting on the CLIs page; summaries in single-model conversations; editing or
regenerating a paragraph; a whole-conversation summary (Analyze does that).

**Success criteria:**
- S1. In a live channel the Summary tab gets a paragraph a few minutes after the discussion starts,
  without reloading.
- S2. Opening an older channel writes its missing paragraphs at once.
- S3. With the CLI failing nothing breaks and the next try waits.
- S4. Existing tests pass; new tests cover material, timing, batching, failure, the CLI call and
  the panel.
- S5. Conversation #19 (622 messages, 29 Nov - 3 Dec) rebuilt from scratch: 53 parts, 10 hours,
  12 four-hour blocks, 4 days on top plus today's open parts (verified 2026-12-03).

## 4. Artefact Inventory
| Element | State | Notes |
|---|---|---|
| migrations `add_summary_to_messages`, `summary_paragraphs`, `summary_levels` | NEW | the second removes the first's column; the third adds the tree |
| `pins/_summary_entry.html.erb` | NEW | one entry, recursive (G9) |
| `Discussion::History`, `Discussion::Prompt.analysis/conclusion` | NEW / TO CHANGE | long threads (G12) |
| `config/application.rb` | TO CHANGE | local time zone (G10) |
| `SummaryParagraph`, `Conversation#summary_paragraphs` | NEW | G1; levels, windows, labels (G8) |
| `Summaries` (`unsummarized`, `due_at`, `foldable`, `fold_due_at`, `request`, `run`, `Runner`, `Summarizer#fold`) | NEW | G2-G5, G8 |
| `SummaryJob` | NEW | delayed run in a detached thread |
| `Discussion::Race#run`, `DiscussionAnalysisJob`, `ConversationsController#show` | TO CHANGE | triggers (G3) |
| `pins/_panel.html.erb`, `pins/_count.html.erb`, `pins_controller.js`, CSS | TO CHANGE | tabs, paragraphs (G6) |
| Tests | NEW | `summaries_test.rb`, `summary_panel_test.rb` |

## 5. Functional Domain Changes
One new table. The schedule lives in memory (`AgentaroRuntime::SUMMARIES` and the async job
queue): after a server restart, the next race or opening the channel schedules again.

## 6. Critical Path
1. Table, material, summarizer, timing, with tests (CLI stubbed).
2. Triggers and broadcast.
3. Panel tab.
4. Real E2E in a test channel, then archive it.

## 7. Control Gates
- **Automated:** full suite plus the new tests.
- **Manual (S1, S2):** live channel in the browser (S2 verified on channel #42: the paragraph
  arrived live a few seconds after opening).
- **Negative gate:** a single-model conversation makes no call and shows no tab.

## 8. Expected Outcome
The owner reads the course of a channel in a few paragraphs and jumps to any part of it.
**Rollback:** revert the commits; the extra table is harmless.

## 9. Open questions (recommendations)
1. **Setting on the CLIs page** for the summarizer CLI/model. Recommended: not now; the env
   variable is enough until Haiku proves too weak.
2. **Single-model conversations.** Recommended: not now; maybe as an option later.
3. **Delay.** Recommended: 3 minutes. Shorter gives thin paragraphs, longer leaves the tab empty
   for too long at the start of a discussion.
