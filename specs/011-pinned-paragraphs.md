# SPEC 011 — Pinned paragraphs

Status: CLOSED (closed by the owner 2026-11-29; all recommendations accepted).
Depends on: SPEC 004 (markdown), SPEC 009 (channels) — both CLOSED.

## 1. TL;DR
Every paragraph of a message can be pinned. Pinned paragraphs are collected in a panel on the
right, in the empty space beside the thread, shown either as plain text (full paragraphs) or as a
compact table. A pin links back to the place it came from.

## 2. Abstract
Long conversations and channel discussions bury the few sentences that matter: a decision, a
command to run, a table of options. Today the owner has to scroll or copy them elsewhere. The
thread is at most 900 px wide, so on a normal screen there is unused space on the right. This spec
uses it for a pin board per conversation: hovering a paragraph shows a pin button; pinned
paragraphs appear in the side panel, stay after reload, and can be unpinned, reordered and copied.

## 3. Objective
**Goals:**
- G1. **Pinnable unit = top-level block** of a rendered message: paragraph, list, table, code
  block, heading, quote. Hovering a block shows a pin button at its right edge (keyboard: focusable
  button). Works for model answers (markdown) and owner messages (blocks split by blank lines),
  in single conversations and in channels, including Analysis, Proposal, Conclusion and Vote result
  cards.
- G2. **Pins panel** on the right, beside the thread, sticky while the thread scrolls, with its own
  scroll. Header: "Pinned (n)", view switch **Text / Table**, "Copy all".
  - *Text view:* each pin rendered as markdown (tables stay tables, code stays code), with a source
    line "#123 · Claude Code · 14:02".
  - *Table view:* one row per pin — `#`, author, excerpt (first ~120 chars), time.
  The chosen view is remembered per browser (open question 2).
- G3. **Jump back:** clicking a pin's source scrolls the thread to the message and briefly
  highlights the pinned block.
- G4. **Manage:** unpin (from the panel or by clicking the pin button again in the thread — pinned
  blocks show a filled pin); reorder by drag (open question 4); "Copy all" copies the pins as
  markdown with their sources.
- G5. **Live:** a pin added in one tab appears in another open tab of the same conversation
  (Turbo Stream).
- G6. **Narrow screens** (< 1200 px, no room on the right): the panel becomes a "📌 n" button in the
  header that opens it as an overlay drawer.

**Out of scope:**
- Pinning an arbitrary text selection (only whole blocks), pins shared across conversations or a
  project-wide board, comments on pins, exporting pins to a file, sending pins to the models
  (open question 3).

**Success criteria:**
- S1. In a conversation with a long answer containing a paragraph, a table and a code block, each
  of the three can be pinned; they appear in the panel in Text view rendered like in the thread.
- S2. Table view shows one row per pin; switching views survives reload.
- S3. After reload the pins are still there; clicking a source scrolls to and highlights the block.
- S4. Unpinning from the panel removes the filled pin in the thread, and the reverse.
- S5. On a 1000 px wide window the panel is a header button with the pin count.

## 4. Artefact Inventory
| Element | State | Notes |
|---|---|---|
| `pins` table | TO CREATE | `conversation_id`, `message_id`, `block_index`, `content` (markdown snapshot of the block), `position`, timestamps; unique (message, block) |
| `Pin` model | TO CREATE | belongs to conversation and message; `excerpt`, `source_label` |
| Block splitting | TO CREATE | split a message's markdown into top-level blocks (Commonmarker AST, source positions) — same split for rendering and for the snapshot |
| `markdown` helper | TO CHANGE | renders blocks wrapped with `data-block="n"` so the pin button and highlight can find them |
| `PinsController` | TO CREATE | create, destroy, reorder (Turbo Stream responses + broadcasts) |
| Message partial | TO CHANGE | pin buttons per block, filled state for pinned blocks |
| `conversations/show` layout | TO CHANGE | two columns: thread + pins panel; drawer below 1200 px |
| `pins` Stimulus controller | TO CREATE | view switch (Text/Table, remembered), copy all, drag reorder, jump + highlight |
| Styles | TO CHANGE | panel, pin button, highlight — all from theme tokens (SPEC 008), contrast test covers new colours |

## 5. Functional Domain Changes
**What is pinned.** A snapshot of the block's markdown at pin time, plus a link to the message and
the block's index. Finished messages do not change, so the snapshot and the link agree; pinning is
offered only on finished messages (not while a message is still streaming).

**Deleting.** Pins belong to the conversation; archiving keeps them, deleting the conversation
deletes them. If the message is gone, the pin keeps its snapshot and shows "(message removed)"
instead of a jump link.

**Panel when empty.** Hidden by default when there are no pins, so the thread looks as today;
the first pin opens it (open question 1).

## 6. Critical Path
1. Block splitting + `data-block` rendering (unit-tested on paragraphs, lists, tables, code,
   headings, owner plain text).
2. `pins` table, model, controller, Turbo Streams.
3. Pin buttons in the thread; panel in Text view.
4. Table view, view memory, copy all, reorder, jump + highlight.
5. Narrow-screen drawer; themes and contrast test.
6. E2E in the browser: S1–S5.

## 7. Control Gates
- **Unit:** block splitting (index stability, nested lists stay one block, tables and fenced code
  are single blocks, CRLF and non-ASCII text); excerpt; source label.
- **Integration:** pin / unpin / reorder via the controller; uniqueness; broadcast to the
  conversation stream; pins of one conversation never shown in another.
- **E2E:** S1–S5 in the real app, light and dark variants of two themes.
- **Negative gate:** rendered pins go through the same sanitizer as messages (no raw HTML);
  pinning does not change what is sent to any CLI; streaming messages have no pin buttons.

## 8. Expected Outcome
The owner pins the important parts of a conversation as they appear and keeps them in view on the
right, as readable text or as a compact table.
**Rollback:** additive; without pins the conversation looks as before.

## 9. Additional Information
**Rejected alternatives:**
- Pinning whole messages — too coarse; the useful part is usually one paragraph of a long answer.
- Free text selection — precise but fragile (selection across blocks, markdown lost); can come
  later on top of the same panel.

**Risks:**
- Narrow layouts: the thread must not shrink below a readable width — hence the drawer below
  1200 px.
- Block indexes depend on the markdown split; using the same splitter for rendering and pinning
  keeps them consistent.

**Open questions (owner decisions):**
1. **Panel with no pins.** Recommendation: hidden until the first pin; afterwards it can be
   collapsed to a thin strip with the count.
2. **Text vs table default.** Recommendation: Text by default; the switch is remembered per browser
   (not per conversation).
3. **Pins and the models.** Recommendation: not now — pins are the owner's notes only. (Later
   option: a `/pins` command or a setting that gives the models the pinned paragraphs as "the
   owner's key points".)
4. **Order.** Recommendation: newest at the bottom (order of pinning), with drag to reorder.
5. **Owner's own messages.** Recommendation: pinnable too (split by blank lines).

## Addendum (owner, 2026-11-29): adjustable widths
Requested during implementation: the widths of the chat and of the pins panel can be changed. A
drag handle sits between the chat and the panel. While the panel is shown, dragging resizes the
panel and the chat takes the remaining space; while the panel is collapsed or there are no pins,
dragging sets the chat's width. Both widths are remembered per browser; double-clicking the handle
restores the defaults. Below 1200 px (drawer) there is no handle.
