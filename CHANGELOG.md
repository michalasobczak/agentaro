# Changelog

What was actually built. Intent and scope live in `specs/`.

## 2026-12-01

### Added
- **Invite models (SPEC 015)** — "+ Invite" turns a single-model conversation into a channel with
  the chosen CLIs; history, pins and the current CLI's session stay, newcomers read the whole thread.
- **Live labels** — "… is thinking / is writing" under the thread for every active model.
- **Full width and hidden sidebar** — ⤢ in the chat header, « in the sidebar; both remembered.

### Changed
- Tables in answers: smaller, compact, scroll sideways instead of squeezing columns.
- Groups & projects: no directory column (shown on hover), aligned columns; sidebar row with +.

### Fixed
- Pin button was off-screen below ~1200 px after the new look.

## 2026-11-30

### Changed
- **ChatGPT-style look (SPEC 014)** — neutral grey palette in light and dark (auto follows the OS),
  quiet sidebar (drawer on phones), centered thread with answers as plain text and the owner's
  messages in grey bubbles, floating composer with round send (↑) and stop (■) buttons. The seven
  SPEC 008 themes are removed; old theme cookies are dropped.

## 2026-11-29

### Added
- **System prompt per CLI (SPEC 013)** — CLIs page with a system prompt and default model per CLI,
  per-CLI instructions in the project form, one combined prompt for turns, channel races, votes,
  conclusions and analyses; "Updated instructions" once for Codex/OpenCode sessions after a change;
  "custom prompt" marker in the conversation header and the participant bar.
- **Pinned paragraphs (SPEC 011)** — every block of a finished message (paragraph, list, table,
  code, heading, quote) can be pinned; pins panel beside the thread with Text and Table views, jump
  back with highlight, unpin, drag to reorder, "Copy all" as markdown, live across tabs, drawer on
  narrow windows; drag handle for the widths of the chat and the panel (remembered per browser).
- **Channel commands (SPEC 010)** — `/stop`, `/conclude` (`/decide`, `/final`) with a closing round
  and a Conclusion card, `/vote` with proposals A-C, ballots and a result card (tally, winner or tie),
  `@all stop` / `@all <question>`; `/` command menu and `@` participant menu in the composer;
  mute per participant (does not speak or read, also after unmuting); header and participant bar
  pinned while the thread scrolls. Verified end to end with Claude Code, Codex and OpenCode.
- **Discussion channels (SPEC 009)** — channel conversations with all CLIs as participants;
  race for the floor (parallel turns, first real text wins and streams, others stopped, `PASS` to
  skip); limits of 2 consecutive and 30 statements since the owner's message; owner messages
  interrupt and restart the race; `@mentions` give the floor directly; participant bar with live
  states, models, add/remove; author colors and `#n` numbers; cross-analysis on demand.
  Verified end to end with Claude Code, Codex and OpenCode.
- **Themes (SPEC 008)** — default, hacker, manager, dev, night, black, solarized, each light
  and dark; mode light/dark/auto (auto follows the OS live); selector with swatches in the sidebar
  footer; choice in cookies and rendered on `<html>` for first paint; all colors, fonts, radii and
  spacing are tokens in `themes.css`; an automated contrast check covers all 14 combinations.
- **Codex adapter (SPEC 007)** — `codex exec --json --skip-git-repo-check`, prompt via stdin,
  `-m` model, `resume <thread_id>`; permission modes map to the Codex sandbox (`bypassPermissions` ->
  `--dangerously-bypass-approvals-and-sandbox`, `plan` -> read-only, others -> workspace-write);
  shell commands and file changes shown as tool calls; Codex's own error message shown on failure;
  model suggestions from `~/.codex/models_cache.json`; binary from `PATH` or the ChatGPT app.
  Verified end to end: Claude -> Codex -> OpenCode -> Codex kept the context and resumed Codex's thread.
- **OpenCode and model switching (SPEC 006)** — OpenCode adapter (`opencode run --format json`,
  prompt via stdin, `-m` model, `-s` resume, `--auto` with `bypassPermissions`); CLI selector and
  model field in the conversation header with suggestions from `opencode models` (cached 10 min);
  one CLI session per (conversation, CLI); catch-up transcript of the messages a CLI has not seen;
  every answer labelled with its CLI and model; a thread note on each switch; "+" reuses the CLI
  and model of the latest conversation in the project. Default OpenCode model:
  `opencode-go/deepseek-v4.1-flash`. Verified end to end: Claude -> OpenCode -> Claude kept the context.
- **Project language** — UI, specifications, README, changelog, code comments and tests are in
  English. Test fixtures recorded from the real Claude CLI keep the model's original output.
- **Organizing (SPEC 003)** — collapsible groups and projects (state stored in the database;
  the group/project of the open conversation is always expanded); drag & drop ordering of
  groups and projects, including moving a project to another group (SortableJS, vendored);
  archive and restore for groups, projects and conversations with an Archive page; permanent
  delete at every level with a confirmation listing what will be deleted; "⋯" menus in the
  sidebar; renaming conversations; a project page listing all its conversations (the sidebar
  shows the 8 most recent).
- **Conversation flow (SPEC 005)** — "+" creates a conversation in one click; the title comes
  from the first message and updates the header and sidebar live; messages sent while the model
  answers appear immediately as "waiting" and are delivered together as the next turn; the text
  field is never disabled or replaced, so typed text is not lost.
- **Markdown and Stop (SPEC 004)** — answers rendered as Markdown (CommonMark + GFM via
  commonmarker), raw HTML from the model escaped, links open in a new tab; Stop button and Esc
  interrupt the running answer (SIGINT, then SIGTERM), keeping the text so far with "⏹ Stopped.";
  Stop also works before the CLI has started.
- **Working directory completion (SPEC 004 G6)** — directory suggestions while typing, Tab
  completes to the common prefix, `~` expands to the home directory; the endpoint answers local
  requests only and lists directories only. Paths are normalized; relative paths are rejected.
- **Usable single-model mode (SPEC 002)** — live streaming via a background job and Turbo
  Streams; one CLI session per conversation (`--session-id`, then `--resume`); per-project
  permission mode passed to the CLI; tools denied by the CLI shown as "denied"; shared project
  instructions passed with `--append-system-prompt`; Enter sends, Shift+Enter adds a new line;
  CRUD pages for groups and projects and a group → project → conversation sidebar.
- **Foundation (SPEC 001)** — Rails 8.1 + SQLite app without Docker; models for groups,
  projects, conversations, messages, tool calls and CLI providers; shared CLI adapter contract
  with contract tests; Claude Code adapter.

### Changed
- Default tool permission mode is `bypassPermissions` (owner decision, SPEC 005); existing
  projects were switched to it. This reverses decision 1 of SPEC 002.
- Prompts are sent to the CLI via stdin instead of argv, so a message starting with `-` is not
  read as a flag.
- The adapter forces UTF-8 on CLI pipes, independent of the server locale.

### Fixed
- OpenCode at a provider error (e.g. the OpenCode Go usage limit) fails at once with the provider's
  message instead of hanging until the 600 s timeout (error logs are read from stderr).
- The channel participant bar shows who is thinking, speaking or passed: it was rendered from a
  participant list loaded earlier and stayed "idle"; state changes and bar updates are now serialized.
- CLIs get `PWD` set to the project directory: OpenCode took its project from `PWD` and worked in
  the Rails server's directory instead of the project (existing OpenCode sessions outside agentaro2 reset).
- The app no longer hangs when a file changes during a long CLI turn: CLI work runs outside the Rails
  executor and code reloading in development is postponed until no CLI work runs; running turns and
  races survive code reloads.
- Stop reaches the whole CLI process group: CLIs started through a wrapper script (the Codex
  launcher is a shell script) are really stopped, in conversations and in channels.
- Collapsing/expanding in the sidebar is saved even when navigating away right after the click.
- CLI failures now show the CLI's own message (e.g. "Failed to authenticate") instead of a bare
  `exit 1`.
- Orphaned answers left "pending" by a server restart are marked as interrupted on boot; queued
  messages are kept and included in the next turn.
- Project table no longer overflows the page on narrow windows.
