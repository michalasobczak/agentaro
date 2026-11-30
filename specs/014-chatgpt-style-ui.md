# SPEC 014 — ChatGPT-style look

Status: IN PROGRESS — the owner asked for a ChatGPT-like look and to go ahead
(2026-11-30); decisions below follow the recommendations and can be changed by the owner.
Depends on: SPEC 008 (replaced), 009, 011, 013.

## 1. TL;DR
The app looks and feels like a modern chat app in the style of ChatGPT: a quiet sidebar, one centered
reading column, answers as plain text without bubbles, the owner's messages in soft grey bubbles,
a floating rounded composer with a round send button, and a neutral grey palette in light and dark.

## 2. Abstract
The UI grew per spec: bordered cards for every answer, a header with metadata, a boxy composer and
seven color themes (SPEC 008). The owner wants the familiar look of current chat apps instead. Work
was started in another session (uncommitted: one token file, no themes, centered thread, answers
without bubbles, off-canvas sidebar on phones) and is finished here with a neutral palette and the
remaining details. Only the look changes: no behavior, routes or data change, and no third-party
names, logos or assets are used.

## 3. Objective
**Goals:**
- G1. **Palette and font** (measured on the reference 2026-11-30): light page and sidebar #fcfcfc with a
  hairline, dark page and sidebar black with #212121 composer and bubbles; 16 px antialiased system
  font, 28 px lines in messages; black (light) / white (dark) primary buttons;
  light, dark and auto (follows the OS, pure CSS). One switch in the sidebar footer cycles
  Auto → Light → Dark.
- G2. **Sidebar:** flat list without borders, "New conversation" at the top, groups/projects/
  conversations as quiet rows with a grey hover/active background; on phones an off-canvas drawer
  with a ☰ button.
- G3. **Thread:** one centered column (max 760 px, adjustable with the SPEC 011 handle); answers as
  plain text (no card, no border); owner messages right-aligned in a rounded grey bubble; channel
  authors keep a colored dot and their `#n`; cards (Analysis, Conclusion, Vote) keep a dashed frame.
- G4. **Composer:** a floating rounded field with a shadow, centered under the thread; a round send
  button with an arrow (↑, labelled "Send" for screen readers) that turns into a round Stop (■) while
  a model answers.
- G5. **Header:** a slim top bar: title, CLI + model selector, pins counter and menu; project and
  permission details in small muted text.
- G6. **Code, tools, notes:** code blocks and tool calls on a light grey background without borders;
  system notes as small centered grey text.

**Out of scope:** new behavior (regenerate, edit message, voice, attachments), a model picker
redesign beyond styling, mobile apps.

**Success criteria:**
- S1. A conversation, a channel, the CLIs page and the groups page look consistent in light and dark;
  text contrast passes the automated check.
- S2. On a 390 px wide screen the sidebar is a drawer and the thread and composer fit without
  horizontal scrolling.
- S3. All existing tests pass; Send, Stop (button and Esc), pins, channels and commands still work.

## 4. Artefact Inventory
| Element | State | Notes |
|---|---|---|
| `tokens.css` | DONE (other session) → TO CHANGE | neutral palette instead of warm |
| `themes.css`, theme picker | REMOVED (other session) | SPEC 008 themes replaced (decision 1) |
| `application.css` SPEC 014 block | DONE (other session) → TO CHANGE | round send/stop buttons, notes, header |
| Composer, turn status | TO CHANGE | ↑ / ■ round buttons with labels |
| Contrast test, appearance tests | DONE (other session) | for the new tokens |

## 5. Functional Domain Changes
None. The mode cookie (`agentaro_mode`) stays; old theme cookies are deleted.

## 6. Critical Path
1. Palette and contrast test. 2. Composer buttons. 3. Detail pass (notes, header, cards). 4. Browser
check light/dark, desktop and phone. 5. Docs, commit.

## 7. Control Gates
- **Automated:** contrast test for both modes; full suite.
- **Manual:** screenshots light/dark, desktop and 390 px; Stop with Esc; pins and channel bar.
- **Negative gate:** no third-party logos, names or assets.

## 8. Expected Outcome
A clean, familiar chat look across the app.
**Rollback:** revert the commit (SPEC 008 themes come back).

## 9. Open questions (owner decisions, answered by recommendation)
1. **Themes from SPEC 008.** Recommendation: drop them (one neutral look, light/dark/auto), as done in
   the started work. Alternative: keep the seven themes as extra palettes on the new layout.
2. **Accent color.** Recommendation: none — black/white buttons and grey highlights like the
   reference; links underlined on hover.
