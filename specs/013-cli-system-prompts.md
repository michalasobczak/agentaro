# SPEC 013 — System prompt per CLI

Status: CLOSED (closed by the owner 2026-11-30; all recommendations accepted).
Depends on: SPEC 002 (project instructions), 006, 007, 009 (CLOSED).

## 1. TL;DR
The owner can write a system prompt for each CLI (Claude Code, OpenCode, Codex, later Grok and Gemini) on a new **CLIs** settings page, and optionally per project. It is added to everything that CLI runs in the app: single conversations, channel statements, votes, analyses and conclusions.

## 2. Abstract
Today there is one place for instructions: **Shared project instructions**, set in the project form and given to every CLI in that project. Claude Code receives them via `--append-system-prompt` on every turn. Codex and OpenCode have no such flag, so the app puts them in front of the first message of a new session. In channels they are joined with the channel rules.

CLIs differ, though. One may need "answer in Polish", another "do not run long benchmarks without asking", and Claude Code may need context that stops its safety notices on security topics. This spec adds a system prompt per CLI, plus an optional per-project prompt per CLI, and defines the order in which all instructions are combined.

## 3. Objective
**Goals:**
- G1. **CLIs page** (sidebar footer link "CLIs"): one card per CLI provider with its command, whether it is found, the default model, and a **System prompt** text area. The prompt is saved per CLI and applies in every project.
- G2. **Per-project prompt per CLI** (open question 1): in the project form, under "Shared project instructions", a collapsible "Per-CLI instructions" with one text area per enabled CLI.
- G3. **One combined system prompt** for each run, built in this order, empty parts skipped:
  1. the CLI's global prompt (G1);
  2. the project's shared instructions (today);
  3. the project's prompt for this CLI (G2);
  4. in channels, the channel rules (SPEC 009) — last, so the participant still answers PASS correctly.
- G4. **Used everywhere** a CLI runs: single conversation turns, channel races, `@all`, `/vote` (proposals and ballots), `/conclude`, Analyze.
- G5. **Changes take effect on the next turn:**
  - Claude Code and Grok get the prompt as a flag on every turn.
  - Codex and OpenCode cannot take a system prompt when a session is resumed. When the combined prompt changed since their session last received it, the next message starts with "Updated instructions: …" once (open question 2).
- G6. **Visible:** the conversation header shows "custom prompt" next to the CLI when one applies; hovering shows the combined prompt.

**Out of scope:**
- Prompts per conversation or per channel participant, prompt templates or libraries, replacing a CLI's built-in system prompt (only appending), prompts for models (the same prompt applies whichever model of that CLI is chosen).

**Success criteria:**
- S1. With "Always end your answer with the word ZEBRA." set as Claude Code's global prompt, a new Claude Code conversation in any project ends with ZEBRA; Codex in the same project does not.
- S2. A Codex conversation started before the prompt was set picks it up on the next message (through "Updated instructions").
- S3. In a channel, a participant with a global prompt still passes (PASS) when it has nothing to add, and its statements follow its prompt.
- S4. Project prompt for one CLI applies only in that project.

## 4. Artefact Inventory
| Element | State | Notes |
|---|---|---|
| `cli_providers.system_prompt` | TO CREATE | text, global per CLI |
| `project_cli_prompts` (or JSON on `projects`) | TO CREATE | per project per CLI (open question 1) |
| `cli_sessions.instructions_digest` | TO CREATE | digest of the combined prompt the session last received (G5) |
| `Instructions` service | TO CREATE | builds the combined prompt (G3); one place used by all callers |
| `ConversationTurn`, `Discussion::Prompt`, `Analysis`, `Ask`, `Vote`, `Contender` | TO CHANGE | use `Instructions` instead of `project.shared_instructions` |
| Codex / OpenCode adapters | TO CHANGE | accept "updated instructions" on resumed sessions |
| `CliProvidersController` + CLIs page | TO CREATE | index, update (prompt, default model) |
| Project form | TO CHANGE | per-CLI instructions |
| Conversation header | TO CHANGE | "custom prompt" marker |

## 5. Functional Domain Changes
**Where prompts live.** The global prompt belongs to the CLI provider record, like its default model. Per-project prompts belong to the project. Both are plain text written by the owner, stored as written and never shown to other users (single-user app).

**How CLIs receive them.**
| CLI | New session | Resumed session |
|---|---|---|
| Claude Code | `--append-system-prompt` | same flag on every turn |
| Grok (SPEC 012) | `--append-system-prompt` / `--rules` | same flag on every turn |
| Codex | in front of the first message | "Updated instructions" in front of the next message, only when changed |
| OpenCode | in front of the first message | same as Codex |

**Catch-up.** When a conversation switches CLI (SPEC 006), the new CLI gets its own combined prompt, not the previous CLI's.

## 6. Critical Path
1. Schema + `Instructions` service with tests (order, empty parts, channel rules last).
2. Replace all direct uses of `shared_instructions` with `Instructions`.
3. Digest + "Updated instructions" for Codex and OpenCode.
4. CLIs page; project form per-CLI section; header marker.
5. E2E S1–S4 on real CLIs; README, CHANGELOG.

## 7. Control Gates
- **Unit:** combined prompt order and joining; digest changes only when the text changes; per-CLI and per-project isolation.
- **Integration:** each caller (turn, race, vote, conclude, analyze) passes the combined prompt; Codex/OpenCode get "Updated instructions" exactly once after a change; argv for Claude Code contains the prompt.
- **E2E:** S1–S4.
- **Negative gate:** a prompt for one CLI never reaches another CLI; the channel rules are not lost when a CLI has a prompt; very long prompts (over 20 000 characters) are refused with a message, not truncated silently.

## 8. Expected Outcome
Each CLI can be tuned once for all projects, and per project where needed, without retyping instructions in conversations.
**Rollback:** additive; empty prompts behave as today.

## 9. Additional Information
**Rejected alternatives:**
- Editing the CLIs' own files (`CLAUDE.md`, `AGENTS.md`, `~/.codex/config.toml`) from the app — they belong to the CLIs and to other tools too; the app should not rewrite them.
- Replacing the CLI's system prompt instead of appending — loses the CLI's own tool instructions.

**Risks:**
- Codex and OpenCode see the prompt as a user message, so they follow it less strictly than a real system prompt.
- Instructions that conflict with the channel rules (e.g. "always answer at length") make PASS less reliable — hence the channel rules come last.

**Open questions (owner decisions):**
1. **Levels.** Recommendation: global per CLI (G1) **and** per project per CLI (G2). Alternative: only global per CLI (simpler; project-specific needs go to the shared project instructions).
2. **Codex/OpenCode after a change.** Recommendation: "Updated instructions" once in front of the next message. Alternative: start a new session for that CLI (clean, but loses its memory of the conversation except the catch-up transcript).
3. **Where the settings live.** Recommendation: a "CLIs" page linked in the sidebar footer next to Archive and Appearance, also showing whether each CLI is found and its default model.
4. **Header marker.** Recommendation: a small "custom prompt" label with the combined prompt on hover, so it is clear why a CLI answers differently.
