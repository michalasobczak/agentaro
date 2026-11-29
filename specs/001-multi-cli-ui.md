# SPEC 001 — Multi-CLI UI (a local tool for working with frontier CLIs)

Status: CLOSED (closed by the owner). Open: Grok and Antigravity [TO BE DETERMINED].

## 1. TL;DR
A local Rails + SQLite application, without Docker, that provides a single interface for working with multiple frontier-model CLIs (Claude Code, Codex, OpenCode, Grok, Antigravity, …). It supports groups and projects, a Claude/Codex-style conversation with a single model, and a discussion among multiple models at once.

## 2. Abstract
Today's AI UIs (Claude, Codex) have no groups or projects in the sense we need, and they lock us into a single vendor. The tool wraps locally installed CLIs as adapters behind a common contract. The user picks a model, a project and a mode: a single-model conversation or a multi-model discussion with cross-analysis. Tool calls must work at least as well as in Claude Code. Distribution is `git clone` + `bundle install` + `rails s`, with no external services.

## 3. Objective
**Goals (measurable):**
- G1. Groups and projects: every conversation belongs to a project, every project to a group; shared context (files, instructions) at the project level.
- G2. "Single model" mode: an interface that behaves like Claude/Codex, for any connected CLI.
- G3. "Discussion" mode: N CLIs hold a natural discussion in a shared thread in which participants respond to one another, plus on-demand cross-analysis (agreement, contradictions, unresolved points).
- G4. Tool calls: every adapter returns tool calls in a single, normalized format; the UI renders them and allows approving/denying them.
- G5. Running without Docker: Ruby + SQLite, a single start command.

**Out of scope (for now):**
- Multi-user hosting, remote auth, billing.
- Own models / own inference.
- Editing files through the UI itself (the CLI does that).

**Success criteria:**
- S1. Connecting a new CLI requires writing one adapter (<300 lines) and passing the contract tests.
- S2. The same tool-call session runs through at least 3 adapters with an identical result in the UI (contract test).
- S3. Fresh clone → working UI in < 10 minutes on macOS, without Docker.

## 4. Artefact Inventory
| Element | Status | Notes |
|---|---|---|
| Rails 8 + SQLite application | TO CREATE | |
| Models: Group, Project, Conversation, Message, ToolCall, CliProvider | TO CREATE | |
| CLI adapter (common interface) | TO CREATE | Claude Code, Codex, OpenCode, Grok, Antigravity |
| Discussion engine (rounds, fan-out, cross-analysis) | TO CREATE | |
| Tool call normalization | TO CREATE | |
| CLI configuration (paths, keys via env) | TO CREATE | |
| Existing CLIs on the machine | EXISTS | external, we do not modify them |
| Number and choice of adapters beyond the first three | [TO BE DETERMINED] | |

## 5. Functional Domain Changes
**Groups and projects.** The user creates a group and projects within it. A project has a working directory, a list of allowed CLIs and shared instructions. Conversations inherit the project's context.

**Single-model mode.** Choice of CLI within a conversation. Streaming responses. History stored in SQLite. Changing the model mid-conversation creates a new turn and does not erase the previous ones.

**Discussion mode (shared thread, not fan-out).** The user picks the participants (CLIs) and a topic. All participants see the same, growing thread and speak in it naturally: they can reply to a specific statement by another participant, agree, disagree, ask follow-up questions. There are no separate, mechanically driven "rounds". Taking the floor (owner's decision): one participant speaks at a time. Whoever first signals the wish to speak and judges that they have something to contribute gets the floor. A participant may also decide they have nothing to add and skip the turn. After each statement the thread is updated and the participants reassess whether they want the floor.
- Tie rule: if two signal at the same time, the one registered first in the system takes the floor. The second one's request expires after that statement; the second may signal again if their contribution still makes sense. (Recommendation, adopted into the spec.)
- Safety limit (default values, configurable): at most 2 consecutive statements by one participant and 30 statements per thread. Values to be tuned after the first tests. The user can step into the thread at any moment, ask a question or redirect the discussion. Cross-analysis is run on demand and works on the whole thread: agreement, differences, unresolved points, each conclusion referencing a specific statement.

**Naturalness principle.** The adapter receives the thread history as messages signed with the author, not just its own prompt. The participant's system prompt says it is holding a discussion with others, not answering the user. A statement should be short, to the point, without repeating the whole thread.

**Tool calls.** The adapter translates native CLI events into the common type `ToolCall{name, args, status, result}`. The UI shows them inline, with approve/deny buttons where the CLI requires it. A mismatch with the native CLI is treated as an adapter bug, not a UI bug.

**Adapters.** Each adapter: starts the CLI process (without a shell, arguments as an array), parses the stream, returns events. The adapter does not write to the database itself.

## 6. Critical Path
1. Rails + SQLite skeleton, models, a single migration, a startup test.
2. Adapter interface + reference adapter (one CLI) + contract tests.
3. Single-model mode end-to-end (conversation, stream, persistence).
4. Tool calls in the reference adapter + rendering in the UI.
5. Second and third adapter, passing the S2 contract tests.
6. Discussion mode: shared thread with multiple participants, floor-taking rule, then on-demand cross-analysis.
7. Groups and projects (may come earlier if it turns out to be a blocker).
8. Distribution: installation instructions, S3 test.

## 7. Control Gates
- **Unit:** every model and every parser has tests. Pass: 100% of tests green.
- **Integration:** single-model mode passes on the reference adapter with a real CLI (or a recorded session). Pass: 3 consecutive runs without error.
- **Contract:** every adapter passes the common contract test suite (stream, tool call, process error, timeout, cancellation). Pass: all green, no exceptions. No room for judgment.
- **E2E:** scenario: create group → project → 3-CLI discussion → cross-analysis → save. Pass: the result is stored in SQLite and visible after a restart.
- **Manual:** the owner judges whether tool calls "work like in Claude" on 5 tasks of their choosing.
- **Negative gate:** no CLI invocation goes through a shell with an untrusted string; no API key ends up in the database or logs.

## 8. Expected Outcome
- A working UI with groups, projects, single-model mode and discussion.
- At least two adapters pass the contract tests; the third according to the decision in section 9.
- Startup instructions.
- **Rollback:** each phase in a separate branch/commit; rolling back = returning to the previous tag. SQLite data is separate from the code and can be deleted without affecting the code.

## 9. Additional Information
**Rejected alternatives (preliminary):**
- Docker Compose — rejected due to the requirement of distribution without Docker.
- Node/Electron — possible, but Rails + SQLite is required by the owner.
- An API wrapper instead of CLIs — rejected, because the CLI brings its own tools and permissions, and tool calls must work like in Claude Code.

**Technical debt / risks:**
- CLIs change their output format without warning. Mitigation: adapter versioning and contract tests run whenever a CLI is updated.
- Different CLIs have different permission models; the UI must not promise more than the CLI allows.
- Costs: each CLI uses its own account; the UI does not count tokens beyond what the CLI reports.

**Dependencies:** CLIs installed on the user's side; Ruby, SQLite.

**Decisions (closed):**
1. First CLIs: Claude Code, Codex, OpenCode.
2. Grok and Antigravity: [TO BE DETERMINED] — we check whether they have official CLIs before adding adapters.
3. Cross-analysis: on demand.
4. Discussion mode: no mechanical rounds; a natural thread, described in section 5.
5. Code: in the `agentaro2` folder, the same way the current project works.
6. Operator and spec closer: the author/owner (a single person). The Rondo method requires a joint review; with a single person, the review is replaced by the owner's decision itself, recorded in section 9.

**Open questions:**
- Order of taking the floor in the discussion (see section 5).
- What exactly "aha" means in the answer to question 1 — I took it as agreement with the proposed list of three CLIs.
