# SPEC 008 — Themes and light / dark / auto mode

Status: CLOSED (closed by the owner 2026-11-29; all recommendations accepted).
Depends on: SPEC 002, 003 (CLOSED).

## 1. TL;DR
The owner picks a theme (default, hacker, manager, dev, night, black, solarized) and a mode (light, dark, auto). Every theme has a light and a dark variant; auto follows the operating system.

## 2. Abstract
Today the UI has one look, with light and dark switched only by the OS (`prefers-color-scheme`). All colors already go through CSS variables on `:root` (`--bg`, `--panel`, `--side`, `--text`, `--muted`, `--line`, `--user`, `--accent`, `--accent-text`, `--err`, `--ok`, `--warn` and their backgrounds), so a theme is a set of values for those tokens, plus optionally fonts. This spec adds seven themes × two variants, a mode setting with auto, and a selector in the UI.

## 3. Objective
**Goals:**
- G1. Themes: `default`, `hacker`, `manager`, `dev`, `night`, `black`, `solarized`, each with a light and a dark variant.
- G2. Mode: `light`, `dark`, `auto`; `auto` follows the OS and reacts live when the OS switches.
- G3. A selector reachable from every page; a change applies immediately without reload and without losing typed text or a streaming answer.
- G4. The choice is remembered and applied on first paint (no flash of the wrong theme).
- G5. Every theme × variant is readable: body text, muted text, links, buttons, code, tool blocks, error/ok/warn notes, the composer, and markdown (tables, quotes, code blocks).

**Out of scope:**
- Custom user-defined themes, per-project or per-conversation themes, syntax highlighting of code blocks, theme import/export.

**Success criteria:**
- S1. All 14 combinations render the conversation page, the groups page and a project page with no unreadable element (contrast of body text at least 4.5:1 against its background).
- S2. Switching theme or mode while a model streams changes the colors immediately; the answer keeps streaming and the text field keeps its content.
- S3. After reload or opening the app in a new tab, the chosen theme and mode show on first paint.
- S4. In `auto`, switching the OS between light and dark changes the variant without reload.

## 4. Artefact Inventory
| Element | State | Notes |
|---|---|---|
| `application.css` color tokens | TO CHANGE | `:root` defaults move to `[data-theme][data-variant]` blocks; add `--font-ui`, `--font-mono`, `--radius` tokens |
| Theme stylesheet(s) | TO CREATE | one block per theme × variant (14 blocks) |
| Layout `<html>` attributes | TO CHANGE | `data-theme`, `data-mode` rendered on the server from the stored choice |
| Stimulus `theme` controller | TO CREATE | applies the choice, resolves `auto` via `matchMedia`, saves the choice |
| Theme/mode selector | TO CREATE | location — open question 2 |
| Hard-coded colors in CSS | TO CHANGE | the 8 remaining literal colors become tokens |
| Theme preview page | TO CREATE | optional, open question 5 |

## 5. Functional Domain Changes
**Choosing.** The selector shows the themes (name + small swatch) and the three modes. The choice applies at once to the whole app.

**Variant resolution.** `light` → light variant, `dark` → dark variant, `auto` → the OS preference, re-evaluated when it changes.

**Theme character** (proposal for discussion, colors are final only after visual review):
- **default** — the current look (light and dark as today).
- **hacker** — terminal: monospace UI font; dark = green on near-black; light = dark green on pale paper.
- **manager** — calm business look: larger, softer UI, rounded cards, blue/teal accent, more white space; dark = slate.
- **dev** — IDE-like: neutral greys, purple accent, monospace for code and tool blocks, denser spacing.
- **night** — easy on the eyes late: dark = deep navy with warm amber accent and low-blue text; light = warm cream with muted contrast.
- **black** — maximum contrast: dark = pure black (OLED) with white text; light = pure white with black text, no greys for body text.
- **solarized** — the Solarized palette (dark: base03 background; light: base3 background), accent blue, standard Solarized accent colors for ok/warn/error.

## 6. Critical Path
1. Replace the remaining literal colors with tokens; add font/radius tokens; `default` theme reproduces today's look exactly.
2. Storage and first-paint application (`data-theme` / `data-mode` on `<html>`), Stimulus controller with `auto`.
3. Selector UI.
4. The six remaining themes, both variants.
5. Visual review of all 14 combinations (screenshots), contrast check, adjustments.

## 7. Control Gates
- **Unit/system:** the layout renders `data-theme` / `data-mode` from the stored choice; unknown values fall back to `default` / `auto`.
- **Contrast:** an automated check of text-on-background token pairs for all 14 combinations (≥ 4.5:1 for body text, ≥ 3:1 for muted text and UI borders of controls).
- **Visual:** screenshots of the conversation page (with markdown, tool calls, an error note, a queued message), groups page and project page for every combination; the owner reviews them.
- **Manual:** switching during a streaming answer (S2), reload (S3), OS switch in auto (S4).
- **Negative gate:** no external fonts or CDNs (the app works offline); no page reload on switching.

## 8. Expected Outcome
Seven themes with light and dark variants and a light/dark/auto mode, chosen from the UI, applied instantly and remembered.
**Rollback:** CSS and a small controller; reverting the commits restores the current look.

## 9. Additional Information
**Rejected alternatives:**
- A separate stylesheet file per theme loaded on demand — a flash while loading and more requests; all themes together are a few kilobytes of variables.
- Only OS-driven dark mode (today) — the owner wants an explicit choice.

**Risks:**
- Fonts: themes that change the UI font (hacker, manager) rely on fonts installed on the machine; fallbacks keep them readable.
- Fourteen combinations multiply visual-review effort; the token approach keeps components unchanged.

**Open questions (owner decisions):**
1. **Where is the choice stored?** Recommendation: a cookie read by the server (no flash, no database change, single owner); the same choice in every browser tab. (Alternative: a settings row in the database — same choice across browsers/machines.)
2. **Where is the selector?** Recommendation: a small "Appearance" button in the sidebar footer next to Archive, opening a popover with theme swatches and a light/dark/auto toggle.
3. **Theme character** as proposed in section 5? In particular: may themes change fonts and spacing (hacker = monospace UI, manager = larger and softer, dev = denser), or only colors? Recommendation: colors + fonts + spacing tokens, layout unchanged.
4. **Defaults** for a fresh install? Recommendation: `default` + `auto` (today's behaviour).
5. **Preview page** listing all themes side by side for review? Recommendation: no separate page; the popover swatches plus the screenshot review in the control gates are enough.
