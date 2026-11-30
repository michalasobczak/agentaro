# SPEC 012 — Grok adapter (Grok Build CLI)

Status: CLOSED (closed by the owner 2026-11-29; all recommendations accepted).
Depends on: SPEC 001, 002, 004, 005, 006, 007, 009 (CLOSED). Resolves SPEC 001 open question 2 for Grok.

## 1. TL;DR
Add xAI's official coding CLI, **Grok Build** (`grok`), as the fourth CLI behind the adapter contract: any conversation can run on Grok and switch to and from Claude Code, OpenCode and Codex with catch-up, and Grok can take part in channels (races, `@grok`, `/vote`, `/conclude`, mute) with no other changes.

## 2. Abstract
SPEC 006 made the app multi-CLI and SPEC 007 showed that a new CLI is one adapter, one provider record and recordings for the contract tests. Grok Build has a headless mode with streamed JSON, sessions, model selection, permission modes and a system-prompt flag, so it fits the same pattern. Unlike Codex (SPEC 007), Grok is **not installed** here yet and part of its headless output is **not documented**; the first step is therefore installing it, letting the owner sign in, and recording real turns. The adapter is written against those recordings, not against the documentation.

What the official documentation (docs.x.ai, read 2026-11-29) says — to be confirmed on the installed CLI:
- **Install:** `curl -fsSL https://x.ai/cli/install.sh | bash`, or `npm install -g @xai-official/grok`. Updates: `grok update`; scripts should pass `--no-auto-update` (or `GROK_DISABLE_AUTOUPDATER`).
- **Sign-in:** browser sign-in on the first `grok` run (xAI account), `grok login --device-auth`, or `XAI_API_KEY`. Credentials live in `~/.grok` (`$GROK_HOME`). No plan requirement is stated.
- **Headless:** `grok -p, --single <PROMPT>` with `--output-format plain | json | streaming-json` (newline-delimited events). **Not documented:** prompt from stdin, the event types and fields, how the session id is reported, exit codes.
- **Sessions:** `-s, --session-id <UUID>` creates or resumes a named session; `-r, --resume [<ID>]`; `-c, --continue`; stored in `~/.grok/sessions`.
- **Working directory:** `--cwd <PATH>`.
- **Models:** `-m, --model <MODEL>`, `grok models` lists them; default from `~/.grok/config.toml` (`[models] default`), e.g. `grok-build`. `--effort <LEVEL>` for reasoning effort.
- **Permissions:** `--permission-mode <mode>` (named: `acceptEdits`, `dontAsk`, `bypassPermissions`), `--always-approve`, `--allow` / `--deny` rules, `--sandbox off | workspace | read-only | strict`.
- **Instructions:** `--append-system-prompt` (alias of `--rules`), `--system-prompt` (replaces it).
- **Alternative protocol:** `grok agent stdio` (ACP, JSON-RPC over stdin/stdout) with documented `session/new`, `session/prompt` and `session/update` (`agent_message_chunk`) messages.
- **Reported (secondary source, 2026-11-27):** version 1.0.92 ends headless sessions after 5 minutes of inactivity.

## 3. Objective
**Goals:**
- G1. `Cli::Grok` adapter passing the shared contract tests, capability flags set from the recordings (expected: `assigns_session_id? = true` via `-s <UUID>`; `streams_deltas?` true if streaming-json sends text fragments; `reports_denials?` true if denied tools are reported).
- G2. `grok` provider record (enabled only when the command is found), in the conversation switcher with model suggestions from `grok models` (cached like OpenCode's).
- G3. Grok tool activity in the thread like the other CLIs: commands with output and status, file edits with paths, denials when reported.
- G4. Grok errors (not signed in, unknown model, usage limits, provider errors) shown as the CLI's own message, **at once** — no waiting for the 600 s timeout (the OpenCode lesson, commit 73e7dfc).
- G5. Grok in channels: a participant like the others (race, PASS, `@grok`, `/vote`, `/conclude`, mute, Stop kills its process group).
- G6. Project permission modes map to Grok:

| Project mode | Grok flags (to confirm) |
|---|---|
| `plan` | `--sandbox read-only` |
| `default` / `acceptEdits` | `--permission-mode acceptEdits` (`--sandbox workspace`) |
| `bypassPermissions` | `--always-approve` |

**Out of scope:**
- Antigravity, Grok worktrees (`-w`), subagents and memory settings, reasoning effort in the UI, token or credit usage, MCP configuration, updating Grok from the app.

**Success criteria:**
- S1. A conversation on Grok answers, uses a tool (e.g. `date`), and the second turn remembers the first (resume).
- S2. Switching Claude Code → Grok → Codex in one conversation keeps the thread (catch-up), as in SPEC 006.
- S3. In `plan` mode a write attempt is blocked; in `bypassPermissions` it succeeds.
- S4. An unknown model or a signed-out CLI shows Grok's error in the thread within seconds.
- S5. A channel with Claude Code, Codex and Grok: Grok passes or speaks, answers to `@grok`, takes part in `/vote`; Stop ends it within a few seconds with no orphan processes.

## 4. Artefact Inventory
| Element | State | Notes |
|---|---|---|
| Grok Build CLI | TO INSTALL | with the owner's approval (open question 1); sign-in by the owner |
| `Cli::Grok` | TO CREATE | headless streaming-json (open question 2) |
| `Cli::Registry` | TO CHANGE | `"grok" => Grok` |
| Provider migration + seeds | TO CREATE | `detect_command`; enabled only when found |
| Recordings `test/fixtures/files/grok_*.jsonl` | TO CREATE | tool turn, resume, error, denial (if any) |
| Contract + adapter tests | TO CREATE | `test/adapters/cli/grok_test.rb` |
| README, CHANGELOG | TO CHANGE | |

## 5. Functional Domain Changes
None beyond a new CLI: turns, switching, catch-up, channels and the UI stay as they are. If something has to change outside the adapter, it is a gap in the adapter contract and is fixed in the contract.

**Prompt delivery.** The contract sends prompts on stdin, never in argv (long catch-up transcripts, process lists). If `grok -p` cannot read stdin, see open question 2.

**Timeouts.** The app's own 600 s turn timeout stays. If the reported 5-minute inactivity limit ends long Grok turns (e.g. a long command), the error is shown as such; a workaround is a follow-up.

## 6. Critical Path
1. Install Grok, owner signs in; record real turns in a scratch directory: plain answer, tool call, resume, model error, signed-out error, plan-mode write, Stop.
2. Adapter + recordings + contract tests.
3. Provider record, model list, permission mapping.
4. Channel participation and Stop (process group).
5. E2E S1–S5; README and CHANGELOG.

## 7. Control Gates
- **Unit / contract:** event parsing from the recordings; argv for new / resumed sessions, model, permission modes, system prompt; error message extraction; PWD and cwd.
- **Integration:** a turn and a channel race with a fake Grok (wrapper script) — Stop kills the group.
- **E2E:** S1–S5 on the real CLI.
- **Negative gate:** no credentials read, printed or stored by the app (sign-in stays in `~/.grok`); no `XAI_API_KEY` in the repository; auto-update never runs from a turn (`--no-auto-update`).

## 8. Expected Outcome
Grok is available like Claude Code, OpenCode and Codex: in single conversations, in the switcher with its models, and as a channel participant.
**Rollback:** additive — disable or remove the `grok` provider.

## 9. Additional Information
**Rejected alternatives:**
- xAI API directly (without the CLI) — the app's principle is driving the vendors' own CLIs with their tools and permissions, not reimplementing an agent.
- Community "grok-cli" projects — not official; Grok Build is.

**Risks:**
- Undocumented streaming-json format may change between versions (frequent updates) — recordings pin the version; a format change fails the contract tests, not silently.
- The 5-minute inactivity limit (if real) may cut long tool runs.
- Name confusion in sources (xAI / SpaceXAI) does not affect the CLI.

**Open questions (owner decisions):**
1. **Installation.** Recommendation: `npm install -g @xai-official/grok` (versioned package, no piped shell script), run by me after your approval in this spec; you sign in yourself (`grok`, browser). Alternative: the official `curl … | bash` script, run by you.
2. **Protocol.** Recommendation: headless `grok -p … --output-format streaming-json` with the prompt on stdin if Grok supports it; if it only accepts the prompt in argv, still headless with the prompt in argv (up to a size limit, larger prompts are refused with a message). Fall back to ACP (`grok agent stdio`) only if streaming-json turns out unusable (no session id, no tool events).
3. **Permission mapping.** Recommendation: the table in G6, confirmed by the plan-mode write test (S3).
4. **Default model.** Recommendation: Grok's own default (`grok-build` per docs), changeable in the switcher like other CLIs.
5. **Channel name and handle.** Recommendation: provider name "Grok", handle `@grok`.
