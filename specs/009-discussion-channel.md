# SPEC 009 — Discussion channel with all models

Status: CLOSED (closed by the owner 2026-11-29; all recommendations accepted).
Depends on: SPEC 001 (discussion mode, section 5), 005, 006, 007 (CLOSED).

## 1. TL;DR
A new conversation type: a chat channel in which the owner and several CLIs (Claude Code, Codex, OpenCode, each with its model) talk in one shared thread. Nobody speaks in fixed rounds: whoever starts saying something useful first gets the floor; the others hold back, and anyone may pass.

## 2. Abstract
SPEC 001 set the rules of the discussion mode: one shared, natural thread, not fan-out; the floor goes to whoever first signals they have something to contribute; ties go to the one registered first, and the other may signal again; at most 2 consecutive statements per participant and 30 per thread; the owner can step in at any time; cross-analysis on demand. SPEC 006 gave every CLI its own session per conversation with catch-up of the messages it has not seen, which is exactly what a participant needs to follow a shared thread. This spec turns those rules into a working channel.

The key difficulty: a CLI cannot "raise a hand" cheaply — every call starts a process and a model turn. This spec therefore uses a **race for the floor**: after each new message, all eligible participants are asked in parallel to either answer `PASS` or speak; the first one whose answer starts with real text takes the floor, its text streams into the channel, and the others are stopped at once.

## 3. Objective
**Goals:**
- G1. Conversation type "channel": a set of participants (CLI + model each), chosen when the channel is created and editable later.
- G2. Floor taking by race (section 5), with the SPEC 001 limits: max 2 consecutive statements per participant, max 30 statements (see open question 3).
- G3. The owner writes at any time; a message from the owner interrupts the current race or statement and starts a new race that includes it.
- G4. Participants see the thread as a conversation with others: every message is labelled with its author, and the participant prompt tells them they are in a group discussion, should be brief, may reply to anyone, and should answer `PASS` if they have nothing to add.
- G5. Channel UI: messages with author name and color per participant, a participant bar in the header showing each participant's state (idle, thinking, speaking, passed, error), Stop for the whole channel.
- G6. Addressing: `@claude`, `@codex`, `@opencode` in the owner's message gives that participant the floor directly, without a race (open question 4).
- G7. Cross-analysis on demand: a button produces a summary of agreement, contradictions and open points, each referencing statements by number.

**Out of scope:**
- Grok and Antigravity adapters, voting or structured debate formats, participants calling each other's tools, scheduled or autonomous discussions without the owner, tuning the limits automatically.

**Success criteria:**
- S1. A channel with Claude Code, Codex and OpenCode: the owner asks one question; at least two different participants speak, at least one refers to another participant's statement, and the discussion stops by itself when everyone passes.
- S2. When the owner writes during a statement, the statement stops (keeping its text with "⏹ Interrupted"), and the next race includes the owner's message.
- S3. No participant speaks more than twice in a row; the channel pauses at the statement limit and says so.
- S4. `@codex what do you think?` makes Codex answer without a race.
- S5. Cross-analysis lists agreements, contradictions and open points with statement numbers that match the thread.

## 4. Artefact Inventory
| Element | State | Notes |
|---|---|---|
| `conversations.mode = "channel"` | TO CHANGE | the column exists (`single` today) |
| Table `participants` (conversation, provider_key, model, position, color) | TO CREATE | |
| `DiscussionRace` service | TO CREATE | runs the race, picks the speaker, stops the others, enforces limits |
| `ConversationTurn` | TO CHANGE | reused per participant: session, catch-up, streaming, stop; author from the participant instead of the conversation |
| Participant prompt | TO CREATE | group-discussion instructions + `PASS` rule (appended to project instructions) |
| Channel view | TO CREATE | participant bar with states, author colors, Stop, "Analyze" button |
| New-channel flow | TO CREATE | "+ Channel" with participants preselected (open question 1) |
| Cross-analysis | TO CREATE | one CLI turn over the whole thread, stored as a system-styled message |
| Message numbering in channels | TO CREATE | `#n` shown on statements for references |

## 5. Functional Domain Changes
**The race.** After every new message in the channel (owner's or a participant's), every eligible participant starts a turn in parallel. Each receives what it has not seen (catch-up, SPEC 006) and the instruction: "If you have something worth adding, say it now; otherwise answer exactly PASS." Then:
- the first participant whose output begins with text other than `PASS` **takes the floor**: its message appears in the channel and streams live; all other running turns are stopped immediately (SIGINT, as Stop does);
- a participant that answers `PASS` sits out this race;
- tool calls made before speaking (e.g. reading a file) do not claim the floor — only text does;
- if everyone passes, the channel goes quiet and waits for the owner.
"First" is the order in which text arrives in the app; a tie within the same moment goes to the participant registered first (SPEC 001 tie rule).

**Losers' sessions.** A stopped participant may have started a draft inside its own CLI session. Its next catch-up begins with: "Your previous draft was not posted — another participant spoke first." The discarded draft is never shown in the channel.

**Eligibility and limits.** A participant who has made 2 consecutive statements sits out the next race. When the statement limit is reached, the channel pauses with a note and continues only after the owner writes (open question 3).

**The owner.** The owner's message always goes into the thread at once (SPEC 005). If a race or statement is running, it is interrupted; a partly spoken statement stays with "⏹ Interrupted". A new race starts with the owner's message included.

**Participant prompt.** Appended to the project instructions: you are one of several AI participants (names listed) and the owner in a group discussion; messages are labelled by author; be brief and specific; reply to others by name when relevant; do not repeat what was said; if you have nothing to add, answer exactly `PASS`.

**Cross-analysis.** "Analyze" runs one turn on a chosen participant (open question 5) with the whole thread; the result is stored as a distinct "Analysis" message with references `#n`.

**Single-model conversations** stay as they are; a single conversation can be turned into a channel later only if the owner wants it (out of scope now).

## 6. Critical Path
1. Data: `participants`, channel mode, author per participant; creating a channel.
2. Participant prompt and `PASS` handling on one participant (no race yet).
3. `DiscussionRace`: parallel turns, first-text wins, stop the others, limits, quiet when all pass.
4. Owner interruption and `@mention` direct floor.
5. Channel UI: participant bar with live states, colors, numbering, Stop.
6. Cross-analysis.
7. E2E on the real CLIs: S1–S5; tune the prompt.

## 7. Control Gates
- **Unit:** race decision with scripted fake participants (who speaks first, PASS, tie by registration order, 2-consecutive rule, limit, everyone passes); PASS detection with token deltas ("P", "AS", "S") and whole blocks; `@mention` parsing.
- **Integration:** stopped participants are interrupted (process gone) and their drafts not stored; the next catch-up of a stopped participant contains the "draft was not posted" note; owner message during a statement interrupts it.
- **E2E:** S1–S5 on real Claude Code, Codex and OpenCode.
- **Manual:** the owner holds a real discussion and judges whether it reads naturally.
- **Negative gate:** never two statements streaming at once; no orphan CLI processes after a race (checked by pid); the 30-statement limit cannot be exceeded by concurrent races.

## 8. Expected Outcome
A working discussion channel with all installed CLIs, following the SPEC 001 rules, where the owner can join, redirect, address one participant, and ask for a cross-analysis.
**Rollback:** additive — new mode, new table, new service; single-model conversations are untouched.

## 9. Additional Information
**Rejected alternatives:**
- Fixed rounds (each participant in turn) — rejected in SPEC 001: not a natural discussion.
- Separate "do you want to speak?" bid calls before each statement — doubles the latency of every statement (two CLI calls in a row) and the bid itself costs a full model turn.
- Everyone writes a full answer, the fastest finished one is posted — favours short answers and wastes whole turns; the race stops the others as soon as someone starts speaking.

**Risks:**
- Cost: every race starts a turn on every eligible participant; the losers are stopped early, but each still pays for reading the context. With 3 participants and 30 statements this is up to ~90 short CLI turns.
- Fast models win more often (the fastest to start text takes the floor). The 2-consecutive rule limits domination; tuning may be needed (open question 2).
- Codex often starts with a short preamble ("I'll check…"), which would claim the floor. The participant prompt forbids preambles; to be verified in E2E.
- Interrupting a CLI mid-turn may leave its session in an odd state; covered by the "draft not posted" note and verified per CLI in E2E.

**Open questions (owner decisions):**
1. **Creating a channel and its participants.** Recommendation: "+ Channel" next to "+" in a project creates a channel with all enabled CLIs, each with its remembered default model; participants can be added, removed or switched (CLI/model) from the header.
2. **Fairness.** The race favours the fastest model. Recommendation: accept it for now (it is the owner's "first to speak" rule) with the 2-consecutive limit; revisit after E2E.
3. **Statement limit.** SPEC 001: 30 per thread. Recommendation: 30 statements since the owner's last message (the owner writing resets the counter), so a long channel never locks up permanently.
4. **`@mention`.** Recommendation: yes — `@name` gives that participant the floor without a race; several mentions = those participants speak in the order mentioned.
5. **Who does cross-analysis.** Recommendation: a selector next to "Analyze" defaulting to Claude Code.
6. **Showing passes.** Recommendation: passes are shown only as a state in the participant bar ("passed"), not as messages in the thread.
