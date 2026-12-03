# Agentaro

A local web UI for frontier AI coding CLIs. Agentaro wraps the CLIs you already have
installed (Claude Code, OpenCode and Codex) behind one interface with
groups and projects, a Claude-like single-model chat, and — later — a multi-model
discussion mode with on-demand cross-analysis.

It is a plain Rails + SQLite app: no Docker, no external services. Clone, install
gems, run.

![Agentaro: groups & projects, a streamed answer with a pinned paragraph, inviting Codex into a channel, full width and dark mode](docs/demo.gif)

## Status

| Area | State |
|---|---|
| Single-model chat with Claude Code (streaming, tools, sessions, Stop) | done |
| Groups & projects (collapse, drag & drop order, archive, delete) | done |
| OpenCode adapter, choosing/switching CLI and model per conversation | done |
| Codex adapter | done |
| ChatGPT-style look, light/dark/auto mode (replaces the 7 themes) | done |
| Grok / Antigravity adapters | to be determined (official CLIs not confirmed) |
| Discussion channels (all CLIs in one natural thread, race for the floor) + cross-analysis | done |
| Channel Summary tab: short stories of a few minutes, folded into hours, 4-hour blocks and days, by Claude Haiku (SPEC 016) | done |

## Requirements

- macOS or Linux, Ruby 3.4, SQLite 3
- At least one supported CLI on `PATH` and logged in (Claude Code, OpenCode and/or Codex). For Claude Code:

  ```bash
  claude auth status
  ```

  must report `"loggedIn": true`. If it does not, run `claude` once in a terminal and use `/login`.
  Note: the Claude desktop app has its own sign-in; it does not log in the standalone CLI.
  For OpenCode, check that the model you want answers: `opencode run -m opencode-go/deepseek-v4.1-flash "say ok"`.
  `opencode models` lists the whole catalog, including models your account cannot use.
  For Codex, the app uses `codex` from `PATH`, else the binary bundled with the ChatGPT app
  (`/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex`); check `codex login status`.
  Model suggestions come from `~/.codex/models_cache.json`; with no model chosen Codex uses its own config.

## Getting started

```bash
bundle install
bin/rails db:prepare db:seed
bin/rails server
```

Open http://localhost:3000, create a group and a project (a project is a working
directory the CLI operates in), then click "+" next to the project to start a conversation.

Run the tests:

```bash
bin/rails test
```

## Using it

- **New conversation** — "+" next to a project in the sidebar (one click, no form). The top
  "+ New conversation" button uses the project of the conversation you have open.
  A conversation is titled after its first message; rename it from the "⋯" menu.
- **Chat** — Enter sends, Shift+Enter adds a new line. Answers stream live and are rendered
  as Markdown. Tool calls appear as collapsible blocks with their arguments and results.
- **Discussion channels** — "#" next to a project creates a channel with every enabled CLI. After
  each message all participants decide in parallel whether to speak; the first to start real text
  takes the floor and streams, the others are stopped (`PASS` = nothing to add). At most 2
  statements in a row per participant and 30 since your last message. Your message interrupts
  whatever runs; `@claude`, `@codex`, `@opencode` give one participant the floor directly.
  The participant bar shows each one's state and lets you change models, add or remove CLIs;
  "Analyze" writes a cross-analysis (agreement, contradictions, open points with `#n` references).
- **Invite models** — "+ Invite" in a single-model conversation adds other CLIs: it becomes a
  channel, the history, pins and the current CLI's session stay, newcomers read the whole thread.
- **Live labels and widths** — under the thread, "Claude Code is thinking / writing" per active
  model; ⤢ makes the conversation full width, « hides the sidebar.
- **System prompt per CLI** — the **CLIs** page (sidebar footer) holds a system prompt and default model
  for each CLI, used in every project; the project form adds per-CLI instructions for that project.
  Order: CLI prompt, shared project instructions, project prompt for the CLI, channel rules. Codex and
  OpenCode get changed instructions once in front of the next message of a running session.
- **Pinned paragraphs** — hover any paragraph, list, table or code block of a message and press 📌:
  it goes to the panel on the right (as text or as a table), stays after reload, links back to its
  place, can be reordered by dragging and copied as markdown. Drag the handle between the chat and
  the panel to change their widths (double-click resets). Below 1200 px the panel is a drawer.
- **Channel commands** — type `/` for the menu (and `@` for participants): `/stop` stops the
  discussion; `/conclude [@writer] [focus]` (aliases `/decide`, `/final`) asks for one closing
  statement each and then a Conclusion card; `/vote [question]` collects proposals A, B, C… and
  ballots (`VOTE: B — reason`, no votes for one's own proposal) into a result card; `@all stop`
  stops, `@all <question>` makes everyone answer once. **Mute** (participant bar) keeps a CLI out
  of the discussion and hides from it everything written while it was muted.
- **Look** — a neutral ChatGPT-style chat: centered column, answers without bubbles, floating
  composer with round send/stop buttons. The switch in the sidebar footer cycles Auto (follows the
  OS), Light and Dark. On phones the sidebar is a drawer (☰).
- **Choosing the CLI and model** — the conversation header has a CLI selector and a model field
  (with suggestions). A change applies from the next turn and leaves a note in the thread; every
  answer is labelled with the CLI and model that wrote it. Switching keeps context: a CLI that
  missed part of the thread receives it first as a transcript labelled by author, and each CLI
  resumes its own session when you come back to it. "+" reuses the CLI and model of the most
  recent conversation in the project.
- **Typing while the model answers** — always allowed. Your message appears immediately,
  marked "waiting", and is delivered to the model as the next turn. Several waiting messages
  are delivered together.
- **Stop** — the Stop button or Esc interrupts the running answer. The text so far is kept
  with "⏹ Stopped." and the conversation can continue in the same CLI session.
- **Organizing** — collapse groups and projects, drag them to reorder (or move a project to
  another group), archive anything to hide it without deleting, restore it from the Archive,
  or delete it permanently. Files on disk are never touched.
- **Working directory** — the project form suggests directories as you type; Tab completes,
  `~` is your home directory.

### Permissions

New projects use the Claude Code permission mode `bypassPermissions`: the CLI runs **any**
tool without asking — file edits, WebFetch, arbitrary shell commands — in and outside the
project directory. This is an explicit decision for a single-user local tool (SPEC 005).
You can choose a narrower mode per project (e.g. `acceptEdits`); tools that mode does not
allow are shown in the conversation as "denied".

### Memory across conversations

Each conversation is its own CLI session; conversations do not share chat history. Claude
Code itself, however, loads per-directory memory on every start (your `CLAUDE.md`, its
`~/.claude/projects/<dir>/memory/`, and any SessionStart hooks such as plugins). All
conversations in a project therefore see the same long-term notes. This is Claude Code
configuration, not something Agentaro adds.

## Architecture

```
Browser ──HTTP──▶ Rails controllers ──▶ ConversationTurn.start   (stores the message)
   ▲                                         │
   │ Turbo Streams (Action Cable)            ▼ ConversationTurnJob (in-process :async queue)
   └──────── broadcasts ◀── ConversationTurn#run ──▶ Cli::Registry ──▶ Cli::ClaudeCode / Cli::OpenCode / Cli::Codex
                                                                         │ spawns
                                                                         ▼
                                                   claude -p --output-format stream-json …  |  opencode run --format json …  |  codex exec --json …
```

- **Adapters** (`app/adapters/cli/`) — one class per CLI behind a shared contract
  (`Cli::Base#stream`). An adapter spawns the CLI without a shell (argv array, prompt via
  stdin), parses its native event stream and yields normalized events (`:session`, `:text_delta`,
  `:text`, `:tool_call`, `:tool_result`, `:tool_denied`, `:done`). Capability flags
  (`streams_deltas?`, `reports_denials?`, `assigns_session_id?`) describe what a CLI can do;
  OpenCode, for example, sends whole text blocks instead of token deltas. Adapters never touch the
  database. Adding a CLI means writing an adapter and passing the shared contract tests in
  `test/adapters/cli_contract.rb`.
- **Turns** (`app/services/conversation_turn.rb`) — `start` stores the user message (or
  queues it while a turn is running); `run` executes the CLI in a job, persists text and tool
  calls, broadcasts updates, and then starts a turn for queued messages. Each (conversation, CLI) pair has its own CLI session in `cli_sessions` with the id of the
  last message that CLI has seen; newer messages go to it as a catch-up transcript.
- **Stop** — running turns are tracked in an in-process registry (pid per turn); Stop sends
  SIGINT, then SIGTERM after 3 s. This assumes a single server process.
- **Data** — SQLite. Groups → projects → conversations → messages → tool calls. Groups and
  projects carry `position`, `collapsed` and `archived_at`; conversations carry the
  current CLI and model and `archived_at`; answers carry their author (CLI and model).
- **Frontend** — server-rendered ERB, Turbo + Stimulus via importmap; SortableJS is vendored
  in `vendor/javascript` so the app works offline.

Critical path for a turn: message POST → `ConversationTurn.start` → job → adapter spawns
the CLI → events → broadcasts → final save → next queued turn.

## How work is done here

Work follows the [Rondo](https://workwithrondo.com) process: every change starts as a
specification in `specs/`, agreed with the owner before implementation. Each spec has a
fixed structure (TL;DR, Abstract, Objective, Artefact Inventory, Functional Domain Changes,
Critical Path, Control Gates, Expected Outcome, Additional Information).

- `specs/` — what we intend to build ("I would like")
- `CHANGELOG.md` — what was actually built
- tests — the proof

| Spec | Topic | Status |
|---|---|---|
| [001](specs/001-multi-cli-ui.md) | Multi-CLI UI: scope, architecture, discussion mode | closed |
| [002](specs/002-usable-single-model.md) | Usable single-model mode | closed |
| [003](specs/003-organize-groups-projects.md) | Organizing groups, projects and conversations | closed |
| [004](specs/004-markdown-and-stop.md) | Markdown, Stop, path completion | closed |
| [005](specs/005-conversation-flow.md) | One-click conversations, typing while answering, full permissions | closed |
| [006](specs/006-opencode-and-model-switching.md) | OpenCode adapter, choosing/switching CLI and model | closed |
| [007](specs/007-codex-adapter.md) | Codex adapter | closed |
| [008](specs/008-themes-and-color-modes.md) | Themes and light/dark/auto mode | closed, replaced by 014 |
| [009](specs/009-discussion-channel.md) | Discussion channel with all models | closed |
| [010](specs/010-channel-commands.md) | Channel commands: stop, conclude, vote, "/" menu, mute | closed |
| [011](specs/011-pinned-paragraphs.md) | Pinned paragraphs panel, adjustable widths | closed |
| [012](specs/012-grok-adapter.md) | Grok adapter (Grok Build CLI) | closed, waiting for sign-in |
| [013](specs/013-cli-system-prompts.md) | System prompt per CLI | closed |
| [014](specs/014-chatgpt-style-ui.md) | ChatGPT-style look | in progress (built) |
| [015](specs/015-invite-models-into-a-conversation.md) | Invite models into a conversation | closed |
