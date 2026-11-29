# SPEC 006 — OpenCode adapter and choosing/switching the model per conversation

Status: CLOSED (closed by the owner 2026-11-29; recommendations 2-5 accepted, default OpenCode model chosen by the owner).
Depends on: SPEC 001, 002, 004, 005 (CLOSED).

## 1. TL;DR
Add OpenCode as the second CLI and let every conversation run on Claude Code, OpenCode (with a chosen model) or any future adapter — chosen when the conversation starts and switchable mid-conversation, with each CLI catching up on what it missed.

## 2. Abstract
Today every conversation is hard-wired to Claude Code. OpenCode is installed on the owner's machine with four credential sets and dozens of models, so for OpenCode the choice is "CLI + model", not just "CLI". This spec adds an OpenCode adapter behind the existing contract, a per-conversation model switcher, and a session model that keeps one CLI session per (conversation, CLI). When the conversation switches to a CLI that has not seen the latest messages, that CLI first receives a catch-up transcript of what it missed. The same mechanism is the foundation for the discussion mode from SPEC 001, where several CLIs share one thread.

Facts confirmed on the installed OpenCode 1.18.23 (recordings in this session):
- `opencode run --format json` prints one JSON event per line: `step_start`, `text`, `tool_use`, `step_finish`, `error`. The prompt can be passed via stdin (also when it starts with `-`).
- Text arrives as whole parts — no token-level deltas. Streaming in the UI is therefore block by block for OpenCode.
- `tool_use` arrives once, already finished: `part.tool`, `part.callID`, `part.state.status` (`completed`), `part.state.input`, `part.state.output`.
- Every event carries `sessionID` (e.g. `ses_…`), assigned by OpenCode; it cannot be chosen up front. `-s <sessionID>` resumes it (confirmed: the second turn remembered the first).
- `-m provider/model` selects the model; `opencode models` lists available models.
- Provider errors arrive as `{"type":"error","error":{"data":{"message":…}}}` with exit code 1. On this machine the default model routes to OpenRouter and fails with `401 User not found` (the OpenRouter credential in the OpenCode config is invalid); models of the `opencode` provider work.
- Permissions are governed by OpenCode's own configuration; `--auto` auto-approves permissions that are not explicitly denied. Without `--auto`, `bash` still ran (allowed by the default config). The format of a denied tool was not observed.

## 3. Objective
**Goals:**
- G1. OpenCode adapter passing the shared contract tests (with capability flags for what OpenCode does not emit: token deltas, denial reports).
- G2. Each conversation has a current CLI and, optionally, a model (`provider/model` for OpenCode; empty = CLI default). Both are visible in the conversation header and changeable there at any time, also before the first message.
- G3. One CLI session per (conversation, CLI): switching back to a CLI resumes its own session.
- G4. Catch-up: when a CLI takes a turn and has not seen some messages of the thread (it is new to the conversation, or other CLIs answered meanwhile), its prompt starts with a transcript of the missed messages, labelled by author, followed by the new user message(s).
- G5. Every answer shows which CLI and model produced it.
- G6. Adding a further adapter (e.g. Codex) requires only: the adapter class, a registry entry, a provider record, and passing the contract tests — no changes to turns, UI or switching.

**Out of scope:**
- Codex adapter (next spec), discussion mode (SPEC 001 G3), managing OpenCode credentials or fixing the owner's OpenRouter key, per-message model switching inside a single turn.

**Success criteria:**
- S1. A conversation started on OpenCode with `opencode/deepseek-v4.1-flash-free` answers, shows the `bash` tool call with its output, and the second turn resumes the same OpenCode session (`-s`).
- S2. Switching a conversation Claude → OpenCode → Claude: OpenCode's first turn contains the earlier Claude exchange as catch-up; Claude's next turn uses `--resume` with its original session id and receives only the messages it missed.
- S3. Each assistant message stores and displays its CLI and model.
- S4. The contract test suite runs unchanged in structure for both adapters; differences are expressed only as capability flags.

## 4. Artefact Inventory
| Element | State | Notes |
|---|---|---|
| `Cli::OpenCode` adapter | TO CREATE | argv: `opencode run --format json [-m model] [-s session] [--auto]`, prompt via stdin |
| `Cli::Base` contract | TO CHANGE | new event `:session` (actual session id reported by the CLI); `model:` option; capability flags `streams_deltas?`, `reports_denials?`, `assigns_session_id?` |
| `Cli::ClaudeCode` | TO CHANGE | emits `:session` from `system/init`; accepts `model:` (`--model`) |
| Contract tests | TO CHANGE | capability-aware; OpenCode fixtures recorded from the real CLI |
| Table `cli_sessions` (conversation, provider_key, session_id, last_seen_message_id) | TO CREATE | replaces `conversations.cli_session_id` (migrated) |
| `conversations.model` | TO CREATE | current model for the current CLI; empty = CLI default |
| `messages.provider`, `messages.model` | TO CHANGE / TO CREATE | author of each answer |
| `CliProvider` record `opencode` | TO CREATE | enabled when the `opencode` binary is on `PATH` |
| Model list for the switcher | TO CREATE | from `opencode models`, cached — see open question 2 |
| Conversation header switcher | TO CREATE | CLI select + model field with suggestions |
| `ConversationTurn` | TO CHANGE | session per CLI, catch-up prompt, stores author on the answer |

## 5. Functional Domain Changes
**Choosing the CLI and model.** The header of every conversation shows the current CLI and model with a switcher. A change applies from the next turn; it never rewrites earlier answers. One-click "+" keeps working: a new conversation starts with [TO BE DETERMINED — see open question 4].

**Sessions.** For each (conversation, CLI) the app stores the CLI's session id and the id of the last thread message that CLI has seen. Claude Code keeps the app-generated id (`--session-id`, then `--resume`). OpenCode starts without an id, the adapter reports the `sessionID` from the events, and later turns pass `-s`. Switching away and back resumes the CLI's own session.

**Catch-up.** Before a turn, the app collects thread messages newer than the CLI's `last_seen_message_id`. User messages that triggered this turn are sent as the message; anything older that the CLI has not seen (other CLIs' answers, earlier user messages) is prefixed as a transcript:
"Conversation so far that you have not seen (authors in brackets): [You] … [Claude Code] … [OpenCode · opencode/model] …". After a successful turn, `last_seen_message_id` moves to the newest message included. A CLI that is new to a conversation with history gets the whole history this way.

**Display.** Each answer is labelled with its CLI and model (e.g. "OpenCode · opencode/deepseek-v4.1-flash-free"). Switching is shown in the thread as a small divider ("Switched to OpenCode · …").

**Permissions for OpenCode.** Project `permission_mode = bypassPermissions` → `--auto`. Any other mode → no `--auto`; OpenCode's own configuration decides. The 600 s adapter timeout protects against a CLI waiting for an approval nobody can give in `run` mode.

**Errors.** OpenCode `error` events become the CLI error message shown in the thread (e.g. "CLI error: exit 1: User not found."), so a broken credential is visible, not silent.

## 6. Critical Path
1. Contract changes (`:session`, `model:`, capability flags) with Claude Code adapter updated; existing tests green.
2. Record OpenCode fixtures from the real CLI (text, tool, resume, error); OpenCode adapter passing the contract tests.
3. `cli_sessions` table with migration of existing `cli_session_id`; `ConversationTurn` uses per-CLI sessions.
4. Catch-up prompt and author fields on answers.
5. Header switcher (CLI + model) and provider record for OpenCode.
6. E2E on the real CLIs: S1, S2.

## 7. Control Gates
- **Unit:** OpenCode event parsing (text, tool_use, error, sessionID); catch-up selection (which messages, labels, `last_seen_message_id` advance); session lookup per CLI.
- **Contract:** shared suite for both adapters: text, tool call/result linking, error with detail, prompt via stdin, session start/resume argv, model argv, `on_spawn`, no DB writes; delta and denial tests run only where the capability flag is true.
- **Integration:** switching CLI in the header persists and affects the next turn only; the answer stores `provider` and `model`; existing Claude conversations keep resuming after the migration.
- **E2E:** S1 and S2 on the real `claude` and `opencode`.
- **Manual:** the owner switches a real conversation between Claude and OpenCode and confirms the context carries over.
- **Negative gate:** argv never goes through a shell; no credential, API key or response header from the CLI is stored in the database or logs (OpenCode error events include response headers — only `error.data.message` is kept).

## 8. Expected Outcome
Conversations can run on Claude Code or any OpenCode model and move between them without losing context; adding Codex later is an adapter plus a record.
**Rollback:** one commit per critical-path step; the `cli_sessions` migration is reversible (copies the Claude session id back to `conversations.cli_session_id`).

## 9. Additional Information
**Rejected alternatives:**
- One shared session for all CLIs — impossible, sessions are CLI-specific.
- Always sending the full history as text on every turn — loses the CLIs' native tool context and multiplies token cost (rejected already in SPEC 002); catch-up sends only what a CLI missed.
- Treating each OpenCode model as a separate provider record — dozens of records, and the model list changes; model is a conversation attribute instead.

**Risks:**
- OpenCode's JSON event format may change between versions — contract tests run against recorded fixtures; re-record on upgrade.
- Unknown behaviour when OpenCode needs an approval without `--auto` (not observed) — guarded by the timeout; to be observed in E2E.
- Catch-up transcripts can get long in long threads — acceptable for now; truncation is a later concern.

**Open questions (owner decisions):**
1. Default OpenCode model when none is chosen? The OpenCode default (no `-m`) depends on whichever credentials are configured and failed on this machine. Owner's choice: `opencode-go/deepseek-v4.1-flash` (OpenCode Go subscription; confirmed working with a `bash` tool call after the owner re-entered the OpenCode Go token). Recommendation: the switcher remembers the last model used per CLI; the first default for OpenCode is `opencode-go/deepseek-v4.1-flash`, and the app always passes `-m` explicitly.
2. Model suggestions from a live `opencode models` call (cached for 10 minutes)? Recommendation: yes; the field also accepts any typed `provider/model`.
3. Mid-conversation switching with catch-up as described? Recommendation: yes.
4. Which CLI does one-click "+" use? Recommendation: the CLI and model of the most recently active conversation in that project (Claude Code if none).
5. Permissions for OpenCode: `bypassPermissions` → `--auto`, otherwise OpenCode's config decides? Recommendation: yes.
