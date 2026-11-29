# SPEC 004 — Markdown in responses and the Stop button

Status: CLOSED — scope commissioned by the owner for immediate implementation (small change: spec without a session, operator's decisions below, open for comments).
Depends on: SPEC 002 (CLOSED). SPEC 003 remains open.

## 1. TL;DR
Model responses render as Markdown (headings, lists, code, tables, links), and an in-progress response can be interrupted with the Stop button or the Esc key.

## 2. Abstract
Claude responds in Markdown; the UI shows raw `**`, backticks and `#`. On top of that, there is no way to interrupt a long or misdirected response — you have to wait until it finishes or until the timeout (600 s). The spec adds server-side Markdown rendering (it also works during streaming, because every broadcast re-renders the partial from scratch) and on-demand interruption of the CLI process.

## 3. Objective
**Goals:**
- G1. Assistant messages rendered as Markdown (CommonMark + GFM: tables, strikethrough, autolinks, task lists). User messages remain plain text with line breaks preserved.
- G2. Raw HTML in the model's response is not executed (escaping + sanitization).
- G3. Links from the response open in a new tab.
- G4. During a response, "Stop" is shown in place of "Send"; Stop and Esc interrupt the CLI process. The text generated up to the moment of interruption is saved with the annotation "⏹ Stopped.".
- G5. The conversation can be continued after an interruption (same CLI session).

**Out of scope:**
- Syntax highlighting in code blocks.
- Order of tool blocks relative to text in a response — separate spec.
- Stop with multiple server processes (Puma workers > 0) — the process registry lives in the memory of a single process.

**Success criteria:**
- S1. `**x**` renders as `<strong>`, a ```` ``` ```` block as `<pre><code>`, a GFM table as `<table>`.
- S2. A `<script>` in the model's response does not reach the DOM as an element.
- S3. Stop during a response ends the CLI process within ≤ 5 s, the message goes from `pending` to `ok` with the annotation "⏹ Stopped.", and the composer unlocks.
- S4. A Stop sent before the job has started (first second) also ends the turn without running the CLI.

## 4. Artefact Inventory
| Element | Status | Notes |
|---|---|---|
| Gem `commonmarker` | TO CREATE | precompiled, no compiler needed |
| `MarkdownHelper` | TO CREATE | render + sanitization + target=_blank |
| Message partial, `.markdown` CSS | TO CHANGE | |
| `Cli::Base#stream` | TO CHANGE | `on_spawn:` option (process pid) |
| `ConversationTurn` | TO CHANGE | registry of running turns, `cancel`, "stopped" state |
| Endpoint `POST /conversations/:id/stop` | TO CREATE | |
| Composer | TO CHANGE | Stop button, Esc |

## 5. Functional Domain Changes
**Markdown.** Assistant content goes through CommonMark with GFM extensions, with raw HTML disabled, and the result additionally goes through a sanitizer with an allowlist of tags. During streaming, unclosed constructs (e.g. an open code block) may temporarily look different — the final appearance is settled once the response finishes.

**Stop.** When a conversation has a `pending` response, the composer shows "Stop" instead of "Send". Stop (or Esc in the text field) sends an interruption request. The server marks the turn as stopped and sends SIGINT (like Ctrl+C) to the CLI process, and after 3 s, if the process is still running, SIGTERM. If the job has not started yet, it will start, see the stop marker and end the turn without running the CLI. The message gets the text so far + "⏹ Stopped." and status `ok`. The CLI session is saved if the CLI managed to generate something.

## 6. Critical Path
1. Markdown: gem, helper, partial, CSS, tests.
2. Stop: `on_spawn` in the adapter, registry in `ConversationTurn`, endpoint, composer, tests.
3. E2E in the browser on a real `claude`.

## 7. Control Gates
- **Unit:** helper: S1, S2, link with `target="_blank" rel="noopener noreferrer"`. Turn: interruption mid-response (fake CLI with a delay) → status `ok`, annotation, no `pending`; interruption before the job starts → CLI not run.
- **Contract:** the adapter calls `on_spawn` with the pid of the running process.
- **Integration:** `POST stop` for a conversation without an in-progress response does nothing and returns success; the composer in the `pending` state contains the Stop button.
- **E2E:** long response on a real `claude` → Stop → message completed, a following message in the same conversation works (S3, G5).
- **Negative gate:** the model's raw HTML is never rendered as HTML; the signal is sent only to the pid registered for the given turn.

## 8. Expected Outcome
Responses look like in Claude, and a failed response can be interrupted without waiting.
**Rollback:** one commit per critical path step.

## 9. Additional Information
**Operator's decisions:**
- Server-side rendering (not JS in the browser): a single source of truth, works with streaming via partial broadcasts, no extra JS library.
- `commonmarker` instead of `redcarpet`: full GFM, precompiled binaries (distribution without a C compiler).
- Interruption = status `ok` with an annotation, not `error`: an interruption is the user's decision, not a failure.
- SIGINT before SIGTERM: gives the CLI a chance to save the session.

**Extension (commissioned by the owner during implementation): working directory path completion.**
- G6. In the project form, the "Working directory" field suggests subdirectories while typing (a dropdown list), and Tab completes to the longest common prefix (like in a shell); `~` means the home directory.
- Behavior: only directories are suggested (no files), prefix matching is case-insensitive, hidden directories only when the typed fragment starts with `.`, at most 50 entries. The saved path is normalized: `~` expanded, trailing `/` removed; a relative path is rejected.
- Gates: Unit — matching, hidden directories, no files, `~`, relative/nonexistent path → empty list, normalization in the model. Integration — the endpoint returns JSON. **Negative gate:** the endpoint responds 403 to a request from outside the local machine (the disk's directory listing must not leak if the server were exposed to the network).

**Risks:** sending a signal to a pid that has already exited and been reassigned — mitigation: the registry removes the pid immediately after the process ends, and the delayed SIGTERM checks whether the entry still exists.
