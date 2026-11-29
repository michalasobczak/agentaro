# SPEC 007 — Codex adapter

Status: CLOSED (closed by the owner 2026-11-29; all recommendations accepted).
Depends on: SPEC 001, 002, 004, 005, 006 (CLOSED).

## 1. TL;DR
Add OpenAI Codex CLI as the third CLI behind the existing adapter contract, so any conversation can run on Codex (with a chosen model) and switch between Claude Code, OpenCode and Codex with catch-up — no changes to turns, UI or switching (SPEC 006 G6).

## 2. Abstract
SPEC 006 made the app multi-CLI: one session per (conversation, CLI), catch-up transcripts, a CLI + model switcher, capability flags. Codex is the next CLI the owner wants. This spec adds a `Cli::Codex` adapter driven by `codex exec --json`, a provider record, model suggestions, and a mapping of the project permission modes to Codex's sandbox. Nothing else in the app should need to change; if it does, that is a defect in SPEC 006's contract and is fixed here.

Facts confirmed on the installed Codex CLI 0.171.0-alpha.13 (recordings in this session):
- **Location:** the binary ships inside the ChatGPT app: `/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex`. It is **not on `PATH`**. `codex login status` → "Logged in using ChatGPT".
- **Non-interactive run:** `codex exec --json [-m model] [-s sandbox] -` reads the prompt from stdin (`-`) and prints JSONL events:
  - `thread.started` with `thread_id` (UUID-like, assigned by Codex);
  - `turn.started`;
  - `item.started` / `item.completed` with `item.type`:
    - `agent_message` (`text`, whole message — no token deltas; Codex often sends a short preamble message, then the final one);
    - `command_execution` (`command`, `aggregated_output`, `exit_code`, `status` `in_progress` → `completed`/`failed`);
    - `file_change` (`changes: [{path, kind}]`, `status`);
    - `error` (non-fatal warning, e.g. unknown model metadata);
  - `turn.completed` with token `usage`;
  - on failure: `{"type":"error","message":…}` and `{"type":"turn.failed","error":{"message":…}}`, exit code 1 (e.g. "The 'no-such-model-xyz' model is not supported when using Codex with a ChatGPT account.").
- **Resume:** `codex exec --json resume <thread_id> -` continues the thread (confirmed: the second turn remembered a word from the first). The resumed turn kept the sandbox of the original session. `resume` has no `-s` flag; it accepts `-c key=value`, `-m` and `--dangerously-bypass-approvals-and-sandbox`.
- **Outside git:** `codex exec` refuses to run outside a Git repository unless `--skip-git-repo-check` is passed. Project working directories are not guaranteed to be Git repos.
- **Sandbox:** `-s read-only | workspace-write | danger-full-access`; `--dangerously-bypass-approvals-and-sandbox` skips approvals and the sandbox. In `read-only`, a blocked write produced **no tool event** — Codex only said so in its text. There is no explicit denial event.
- **System prompt:** `exec` has no system-prompt flag (the project's `AGENTS.md` is read by Codex itself).
- **Models:** no `models` command. `~/.codex/models_cache.json` lists the account's models with `slug` and `visibility` (`list` / `hide`); on this machine: `gpt-6.1-sol`, `gpt-6-astra`, `gpt-6-sol`, `gpt-6-luna`, `gpt-5.6-sol`, `gpt-5.6-terra`, `gpt-5.6-luna`. The default comes from `~/.codex/config.toml` (`model = "gpt-6.1-sol"`, `model_reasoning_effort = "max"`).

## 3. Objective
**Goals:**
- G1. `Cli::Codex` adapter passing the shared contract tests, with capability flags: `streams_deltas? = false`, `reports_denials? = false`, `assigns_session_id? = false`.
- G2. `codex` provider record, available in the conversation switcher, with model suggestions.
- G3. Codex tool activity visible in the thread like other CLIs: shell commands with output and exit status, file changes with paths.
- G4. Codex errors (unsupported model, auth, provider) shown in the thread as the CLI error message.
- G5. Works in project directories that are not Git repositories.

**Out of scope:**
- Discussion mode (SPEC 001 G3), Grok/Antigravity adapters, Codex `review` / `cloud` / `app-server`, reasoning-effort selection in the UI, showing token usage, installing or updating Codex.

**Success criteria:**
- S1. A conversation on Codex answers, shows the `date` command with its output, and the second turn resumes the same thread (`resume <thread_id>`).
- S2. Switching Claude → Codex → OpenCode → Claude keeps context (code-word test, as in SPEC 006 S2); each CLI gets a catch-up of what it missed.
- S3. Choosing an unsupported model shows Codex's own error message in the thread.
- S4. The contract test suite covers three adapters; differences are only capability flags and argv hooks.

## 4. Artefact Inventory
| Element | State | Notes |
|---|---|---|
| `Cli::Codex` adapter | TO CREATE | new: `codex exec --json --skip-git-repo-check [-m model] <sandbox flags> -`; resume: `codex exec --json --skip-git-repo-check resume <id> [-m model] <sandbox flags> -` |
| `Cli::Registry` | TO CHANGE | `"codex" => Cli::Codex` |
| `CliProvider` record `codex` | TO CREATE | command path — see open question 1 |
| Model suggestions | TO CREATE | `Cli::Codex.models` from `~/.codex/models_cache.json` (visibility `list`) |
| Contract tests + fixtures | TO CHANGE / TO CREATE | sanitized recordings: tool turn, resume turn, file change, error turn |
| README, CHANGELOG | TO CHANGE | Codex in prerequisites and status table |

## 5. Functional Domain Changes
**Events → app events.**
- `thread.started.thread_id` → `:session`.
- `item.completed` `agent_message` → `:text` (each message is a separate block, as with OpenCode).
- `item.started` `command_execution` → `:tool_call` (name `shell`, arguments `{command}`, call id = item id); `item.completed` → `:tool_result` with `aggregated_output`, status `ok` when `exit_code == 0`, otherwise `error`.
- `file_change` → `:tool_call` + `:tool_result` (name `edit`, arguments = list of `{path, kind}`).
- Other item types (e.g. MCP calls, web search, plans) → generic tool call with the item type as name and the raw item as arguments, so nothing is silently dropped. Reasoning items are not shown.
- `item.type == "error"` (warning) → ignored for the answer, logged.
- `turn.failed.error.message` / top-level `error.message` → the CLI error detail (`exit 1: <message>`).
- `turn.completed` → `:done`.

**Sessions.** Codex assigns the thread id; the adapter reports it and later turns pass `resume <id>`. Per-(conversation, CLI) sessions and catch-up from SPEC 006 apply unchanged.

**Permissions.** Mapping of the project permission mode — see open question 3. The recommendation keeps the owner's "full permissions" default: `bypassPermissions` → `--dangerously-bypass-approvals-and-sandbox` (Codex runs commands without a sandbox, like Claude Code in bypass mode today).

**System prompt.** Project shared instructions are prepended to the first message of a new Codex session ("Project instructions: …"), as for OpenCode.

## 6. Critical Path
1. Record and sanitize Codex fixtures (tool turn, resume, file change, error) from the real CLI.
2. `Cli::Codex` adapter with the contract tests and Codex-specific parsing tests.
3. Provider record (migration), registry entry, model suggestions.
4. E2E on the real CLIs: S1, S2, S3.
5. README / CHANGELOG.

## 7. Control Gates
- **Unit:** parsing of each event/item type above; argv for new/resume/model/each permission mode; `--skip-git-repo-check` always present; model list from a sample cache file (missing or broken file → empty list).
- **Contract:** the shared suite runs for Claude Code, OpenCode and Codex.
- **Integration:** a conversation switched to Codex runs its next turn on Codex and labels the answer "Codex · model".
- **E2E:** S1–S3 on the real `codex`.
- **Manual:** the owner runs a real Codex conversation in one of their projects.
- **Negative gate:** argv never goes through a shell; no ChatGPT token or contents of `~/.codex/auth.json` are read, stored or logged; usage numbers are not stored (out of scope).

## 8. Expected Outcome
Codex is the third CLI, selectable per conversation with its models, sharing context with Claude Code and OpenCode through catch-up.
**Rollback:** the adapter and the provider record are additive; the migration removes the `codex` record on rollback.

## 9. Additional Information
**Rejected alternatives:**
- `codex app-server` / `--remote` protocol — richer (possibly deltas, approvals) but experimental; `exec --json` matches how the other adapters work.
- `-o/--output-last-message` file instead of JSON events — loses tool calls and intermediate messages.

**Risks:**
- The CLI is an alpha build bundled with the ChatGPT app and updates itself with the app; the event format or path can change — fixtures pin the format, re-record on upgrade.
- No token deltas: answers appear block by block (like OpenCode).
- In bypass mode Codex runs commands with no sandbox in the project directory — same trust level the owner chose for Claude Code.
- Writes blocked by the sandbox are not reported as events; they only appear in Codex's own text.

**Open questions (owner decisions):**
1. **Binary location.** `codex` is not on `PATH`. Recommendation: the provider record stores the command; the migration uses `codex` if it is on `PATH`, otherwise `/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex` if it exists; the record is disabled when neither exists. (Alternative: the owner adds a symlink to `PATH` and the app always uses `codex`.)
2. **Default model.** Recommendation: no `-m` until a model is chosen, so Codex uses `~/.codex/config.toml` (`gpt-6.1-sol` today); the switcher then remembers the last chosen model as for the other CLIs. (Alternative: default explicitly to `gpt-6.1-sol`.)
3. **Permission mapping.** Recommendation: `bypassPermissions` → `--dangerously-bypass-approvals-and-sandbox`; `acceptEdits` and `default` → `workspace-write` sandbox (`-s` for new threads, `-c sandbox_mode="workspace-write"` on resume); `plan` → `read-only`.
4. **Model suggestions.** Recommendation: read `~/.codex/models_cache.json` (models with visibility `list`), cached for 10 minutes; the field accepts any typed model.
5. **Reasoning effort.** The owner's config sets `max`, which is slow and expensive for chat. Recommendation: leave Codex's config in charge for now; an effort selector can come later.
