# SPEC 010 — Channel commands: stop, conclude, vote, and the "/" menu

Status: CLOSED (closed by the owner 2026-11-29; all recommendations accepted).
Depends on: SPEC 009 (CLOSED).

## 1. TL;DR
The owner steers a discussion with commands typed in the channel composer: stop everyone, make them wrap up to a conclusion, or run a vote in which every participant proposes a solution and then all vote. Typing `/` shows the list of commands.

## 2. Abstract
SPEC 009 channels run a free discussion until everyone passes or a limit is reached. The owner can only interrupt by writing or pressing Stop. This spec adds explicit control: commands that change what participants are asked to do. Commands are typed like messages, appear in the thread as command notes, and are interpreted by the app (not sent as free text to the models). A command palette opens on `/`, and `@` suggests participant handles.

## 3. Objective
**Goals:**
- G1. `/stop` (and `@all stop`): stops the running statement and race; nobody speaks until the owner writes again.
- G2. `/conclude` (aliases `/decide`, `/final`, see open question 2): participants wrap up — each may make at most one more short closing statement (final position, no new topics), then one participant writes a **Conclusion** message: the decision, why, and what stays open, with `#n` references.
- G3. `/vote [question]`: two phases.
  1. Proposals: every participant writes its solution (all in parallel, no race; each posted as **Proposal A, B, C…**).
  2. Voting: every participant reads all proposals and casts one vote with a one-sentence reason (open question 4).
  Result: a **Vote result** card with the tally, the winner, and each ballot; a tie is reported as a tie (open question 5).
- G4. `/` at the start of the composer opens a command menu (name, aliases, short description, argument hint); arrows/Tab/Enter choose, Esc closes. `@` opens participant handles the same way.
- G5. Free text after a command is passed on, e.g. `/vote Postgres or SQLite?`, `/conclude focus on backups`.
- G6. Unknown `/something` is not sent; the composer shows "Unknown command" with the menu.

**Out of scope:**
- Commands in single-model conversations, custom user-defined commands, weighted or ranked voting, the owner's ballot counting in the tally (see open question 6), scheduling commands.

**Success criteria:**
- S1. During a running statement, `/stop` ends it within a few seconds; no further statements until the owner writes.
- S2. `/conclude` leads to at most one closing statement per participant and then exactly one Conclusion message referencing statements by number.
- S3. `/vote` with three participants produces three proposals, three ballots and a result card whose tally matches the ballots.
- S4. Typing `/` shows the command list; choosing `/vote` inserts it with its argument hint; typing `@c` suggests `@claude` and `@codex`.

## 4. Artefact Inventory
| Element | State | Notes |
|---|---|---|
| Command parser | TO CREATE | `/name args`, aliases, `@all stop`; returns command or plain message |
| `messages.kind` values | TO CHANGE | add `command`, `proposal`, `ballot`, `vote_result`, `conclusion` (today: `analysis`) |
| `Discussion::Conclude` flow | TO CREATE | closing round + conclusion writer |
| `Discussion::Vote` flow | TO CREATE | proposals in parallel, ballots in parallel, tally |
| Ballot parsing | TO CREATE | participant answers in a fixed format (`VOTE: B — reason`); invalid ballot = abstention, shown as such |
| Channel state | TO CHANGE | phase: discussing / concluding / voting (proposals, ballots) — the race respects it |
| Composer command menu | TO CREATE | Stimulus controller, list from the server (single source of commands) |
| Thread rendering | TO CHANGE | command notes, proposal cards (A, B, C), result card with tally |

## 5. Functional Domain Changes
**Commands in the thread.** A command is stored as an owner message of kind `command` and shown as a compact note ("You: /vote Postgres or SQLite?"). Participants receive commands as instructions, not as discussion content.

**Stop.** Same as the Stop button (SPEC 009), plus a note "Discussion stopped by the owner."

**Conclude.** The channel enters "concluding": the race continues, but each participant gets the instruction "the owner asked to wrap up: give your final position in 1–2 sentences, no new topics, or PASS", and may speak at most once. When everyone has spoken once or passed, the conclusion writer (open question 3) produces the Conclusion message; the channel returns to quiet.

**Vote.**
1. Proposals: every participant gets "propose your solution to: <question or the current topic> — one short paragraph". All run at once and are all posted, labelled A, B, C… in the order they finish.
2. Ballots: every participant gets the proposals and answers `VOTE: <letter> — <one-sentence reason>`. Ballots are shown in the result card (collapsed), not as separate thread messages.
3. Result: tally per proposal, winner, ballots; an invalid answer counts as abstention.
During a vote, the race is paused; an owner message cancels the vote (with a note) and resumes normal discussion.

**Menu.** The commands and their descriptions come from one server-side list, used by the parser, the menu and the README.

## 6. Critical Path
1. Command list + parser + `/stop`; kinds and thread rendering for command notes.
2. Composer menu for `/` and `@`.
3. `/conclude` with closing round and Conclusion message.
4. `/vote`: proposals, ballots, tally, result card.
5. E2E on the real CLIs: S1–S4.

## 7. Control Gates
- **Unit:** parser (commands, aliases, arguments, `@all stop`, unknown commands, text that merely contains a slash); ballot parsing (valid, lowercase, extra text, invalid → abstention); tally and tie.
- **Integration:** `/conclude` limits each participant to one closing statement and creates exactly one Conclusion; `/vote` runs proposals and ballots in parallel and stores the result; an owner message cancels a vote.
- **E2E:** S1–S4 with Claude Code, Codex and OpenCode.
- **Manual:** the owner runs a real vote and a real conclusion and judges whether they are useful.
- **Negative gate:** commands are never sent to a CLI as raw text; a vote cannot run twice at once in a channel; no orphan CLI processes after `/stop` or a cancelled vote.

## 8. Expected Outcome
The owner can stop, wrap up or put a question to a vote with a few keystrokes, choosing commands from a `/` menu.
**Rollback:** additive; channels without commands behave as in SPEC 009.

## 9. Additional Information
**Rejected alternatives:**
- Buttons only (no typed commands) — slower for the owner, who is typing anyway; buttons can come later and call the same commands.
- Ballots as free text interpreted by another model — less predictable than a fixed `VOTE:` line.

**Risks:**
- Models may vote for their own proposal; see open question 4.
- Codex is slow (reasoning `max` in its config); proposals and ballots wait for the slowest participant. A timeout per phase (open question 7) keeps the vote moving.

**Open questions (owner decisions):**
1. **`@all`.** Recommendation: `/stop` and `@all stop` both stop the discussion; additionally `@all <question>` makes every participant answer once, in order, without a race (useful for a quick round of opinions).
2. **`/decide`, `/conclude`, `/final`.** Recommendation: one command `/conclude` with `/decide` and `/final` as aliases. (Alternative: `/decide` = must pick one option, `/conclude` = summary of conclusions, `/final` = immediate conclusion without a closing round.)
3. **Who writes the Conclusion.** Recommendation: Claude Code by default, changeable with an argument (`/conclude @codex`).
4. **Voting for one's own proposal.** Recommendation: not allowed — the ballot prompt excludes the participant's own letter; a vote for it counts as abstention.
5. **Tie.** Recommendation: report the tie and let the owner decide (no automatic runoff).
6. **Owner's vote.** Recommendation: the owner does not vote in the tally; the owner decides anyway.
7. **Phase timeout.** Recommendation: 3 minutes per phase; a participant that has not answered by then is marked "no answer" and the vote continues.

## Addendum (owner, 2026-11-29): mute
Requested during implementation: a participant can be **muted** from the participant bar. A muted
participant neither speaks nor reads: it is left out of races, `@all`, `@mentions`, `/conclude`
and `/vote`, and messages written while it was muted are never sent to it — also after unmuting
(its next prompt says that part of the discussion was hidden), and also not when it writes an
Analysis or Conclusion. Reason: Claude Code answers with safety notices when the owner discusses
security topics. Unmuting restores participation from that point on.
