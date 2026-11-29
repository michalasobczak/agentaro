# SPEC 002 — Usable single-model mode

Status: CLOSED (closed by the owner 2026-11-29).
Depends on: SPEC 001 (CLOSED).

## 1. TL;DR
Bring single-model mode to a state where it can actually be used day to day: the response streams live, Enter sends, groups and projects have their own screens, a conversation with Claude Code keeps a real CLI session, and tool permissions are explicit.

## 2. Abstract
After the first iteration (SPEC 001, critical path steps 1–3) the application works technically but is not fit for work. The page blocks until the CLI response finishes, Enter does not send, groups and projects exist only in the database (seed), and every turn sends the whole history as text to a new `claude` process, so the model loses tool context and we pay for the same context many times over. `-p` mode without a set permission mode silently denies tools that require consent, which breaks goal G4 ("tool calls like in Claude"). CLI errors were turned into a bare `exit 1` (fixed along the way, covered retroactively by this spec). This spec closes these gaps before we start the second adapter and discussion mode.

## 3. Objective
**Goals:**
- G1. Streaming: assistant text appears in the UI while it is being generated (token chunks), tool calls appear at the moment they are made, and the result is appended when it arrives.
- G2. Keyboard: Enter sends, Shift+Enter inserts a new line. While a response is in progress, another message cannot be sent in that conversation.
- G3. Groups and projects in the UI: creating, editing, deleting groups and projects; the sidebar shows group → project → conversations; a new conversation starts from the project's context.
- G4. Real CLI session: a conversation with Claude Code is a single CLI session (`--session-id` on the first turn, `--resume` on subsequent ones), instead of gluing the history into text.
- G5. Tool permissions: every project has an explicitly set permission mode passed to the CLI; tools denied by the CLI are visible in the UI instead of silently disappearing.
- G6. CLI errors show the cause (the CLI's `result` content or stderr), not a bare exit code. *(done, to be covered by a test)*

**Out of scope:**
- Interactive approval of individual tool calls from the UI during a turn (`--permission-prompt-tool`) — separate spec 003, because it requires its own MCP server.
- Second and further adapters (OpenCode, Codex).
- Discussion mode.
- Interrupting an in-progress response with a "Stop" button — SPEC 003.

**Success criteria:**
- S1. The first text chunk appears in the UI before the CLI finishes the process (measured with a test on a fake CLI with a delay between lines).
- S2. The second turn in a conversation runs `claude` with `--resume <the same session_id>` and does not include previous messages in the prompt.
- S3. A tool denied by the CLI (`permission_denials`) is visible in the thread with status `denied`.
- S4. The user creates a group, a project and a conversation solely through the UI, without the console or seeds.

## 4. Artefact Inventory
| Element | Status | Notes |
|---|---|---|
| Turbo + Stimulus (importmap) | EXISTS | installed, unused |
| Action Cable, `async` adapter in dev | EXISTS | sufficient locally, one process |
| `Cli::ClaudeCode` | TO CHANGE | partial messages, session id/resume, permission mode, permission_denials |
| `Cli::Base::Event` | TO CHANGE | new type `:text_delta`, `:session`, status `denied` |
| `ConversationTurn` | TO CHANGE | split into `start` (synchronous) and `run` (in a job) + broadcasts |
| `ConversationTurnJob` | TO CREATE | runs `run` in the background |
| Partial `messages/_message` | TO CREATE | single place for rendering messages (page and broadcast) |
| Stimulus controller `composer` | TO CREATE | Enter/Shift+Enter, lock during a response |
| `GroupsController`, `ProjectsController` + views | TO CREATE | |
| Sidebar in the layout | TO CHANGE | group → project → conversations |
| Columns: `conversations.cli_session_id`, `projects.permission_mode` | TO CREATE | migration |
| `Message.status` | TO CHANGE | `pending` is added |
| Git repository | TO CREATE | SPEC 001 assumes rollback via commits, but the folder is not a repository — [owner's decision] |

## 5. Functional Domain Changes
**Sending a message.** The controller saves the user's message and an empty assistant message with status `pending`, enqueues a job and responds immediately. The conversation page subscribes to that conversation's Turbo Streams channel. The job runs the adapter and replaces the assistant message in the UI after every event. On completion the status changes to `ok` or `error`. While `pending`, the input field is locked, with a visible note that the model is responding.

**Streaming.** The Claude Code adapter runs the CLI with `--include-partial-messages` and emits `:text_delta` for text chunks. Broadcasts are throttled (no more often than every ~100 ms per message) so as not to flood the browser. The full text from the complete `assistant` message is the source of truth stored in the database.

**CLI session.** On the first turn the application generates a UUID, stores it in the conversation and passes `--session-id`. Subsequent turns use `--resume <uuid>` and send only the new message. If the CLI reports that the session does not exist, the application shows an error and suggests a new conversation [TO BE DETERMINED: or automatically starts a new session with the history as text].

**Permissions.** A project has a `permission_mode` field with values accepted by the CLI. Default: [TO BE DETERMINED — I propose `acceptEdits`: file edits within the project directory without asking, shell commands denied and visible as `denied`]. Setting `bypassPermissions` requires an explicit warning in the project form. Denials from `permission_denials` in the CLI result go into the thread as tool calls with status `denied`.

**Groups and projects.** Groups screen: list of groups with projects, create/edit/delete. Project form: name, group, working directory (must exist), shared instructions, permission mode. Deleting a project deletes its conversations — requires confirmation. Sidebar: groups as headers, projects under them, under each project its recent conversations and "+ conversation".

**Shared project instructions.** The field has existed since SPEC 001 but is not used. In this spec we pass it to the CLI via `--append-system-prompt` [to be checked whether the flag exists in the installed version].

**Keyboard.** Enter sends, Shift+Enter inserts a new line, during IME composition Enter does not send.

## 6. Critical Path
1. Migration (`cli_session_id`, `permission_mode`), `pending` status, message partial.
2. Split `ConversationTurn` + job + broadcast of complete messages (no tokens) — the page stops blocking.
3. `composer` controller: Enter, lock while `pending`.
4. Adapter: session (`--session-id`/`--resume`) and `permission_mode`, `permission_denials` → `denied`.
5. Adapter: `--include-partial-messages` → `:text_delta` + broadcast throttling.
6. Groups and projects: controllers, views, sidebar, new conversation from the project's context.
7. Shared project instructions to the CLI.

## 7. Control Gates
- **Unit:** adapter parser for `text_delta`, `permission_denials`, session initialization; Group/Project validations (including rejection of a `permission_mode` outside the list). Pass: all green.
- **Contract:** the common suite from SPEC 001 extended with: argv of the first turn contains `--session-id`, argv of the second contains `--resume` with the same UUID; argv contains `--permission-mode` with the project's value. Pass: all green.
- **Integration:** a job with a fake CLI that prints lines with a delay sends at least one broadcast before the process ends (S1). Pass: test green 3 times in a row.
- **E2E (browser):** group → project → conversation → message sent with Enter → text appears before the response ends → page refresh shows the saved thread. Pass: the scenario passes on a real `claude`.
- **Manual:** the owner confirms that working in the UI is "usable" on 3 of their own tasks.
- **Negative gate:** argv never goes through a shell; `bypassPermissions` is never the default value; no token or `CLAUDE_CODE_*` variable from the host session is stored in the database or logs.

## 8. Expected Outcome
A conversation with Claude Code in the UI behaves like in Claude: the response streams live, context and tools persist between turns, denied tools are visible. Groups and projects are fully managed from the UI.
**Rollback:** after the git decision — each critical path step is a separate commit; the migration is reversible (`db:rollback`).

## 9. Additional Information
**Findings from the session review (actual state):**
- Works: Rails 8.1 + SQLite skeleton, models, Claude Code adapter, single-model mode synchronously; 7 tests green; a real `claude` responded through the application.
- The "CLI error" error had a cause outside the code: the standalone CLI was not logged in (`claude auth status` → `loggedIn: false`); the desktop application has a separate login. The owner logged the CLI in. The adapter was showing a bare `exit 1` at that point — fixed (G6).
- The server on port 3000 was started from the assistant's session, so it will end together with it and inherits the host's `CLAUDE_CODE_*` variables. Going forward the owner starts it themselves (`bin/rails s`).
- A launched `claude -p` fires the user's SessionStart hooks (e.g. Remember) in the project directory — this is CLI behavior, not a bug; the parser ignores them.

**Rejected alternatives:**
- Polling instead of Turbo Streams — simpler, but does not meet S1 at a reasonable interval.
- Gluing the history into the prompt (current state) — loses tool context and multiplies token cost; replaced by the CLI session.
- Solid Queue in dev — an unnecessary extra process; the `async` adapter is enough for a single local user.

**Risks:**
- The `--include-partial-messages` format (`stream_event` events) must be confirmed on the real CLI before implementing step 5; contract tests on a recording from the real CLI, not on hand-written JSON.
- The `async` adapter loses jobs on server restart — the message stays `pending`. Mitigation: at startup, mark orphaned `pending` messages as `error` with a description.

**Decisions (closed):**
1. Default project permission mode: `acceptEdits`. `bypassPermissions` only with a warning in the form. **Changed in SPEC 005: `bypassPermissions` by default (owner's decision 2026-11-29).**
2. "Stop" button: out of scope, in SPEC 003.
3. Vanished CLI session: an error in the thread and a suggestion of a new conversation, without a silent fallback.
4. `git init` in `agentaro2`: yes, now; a commit after each critical path step.
5. `--append-system-prompt` exists in the installed CLI version — shared project instructions go through this flag.
