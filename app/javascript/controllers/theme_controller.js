import { Controller } from "@hotwired/stimulus"

// SPEC 014: cycles the mode auto → light → dark on <html> at once (no reload) and stores it in
// a cookie so the server renders it on first paint. "auto" is pure CSS (prefers-color-scheme).
const YEAR = 60 * 60 * 24 * 365
const MODES = ["auto", "light", "dark"]
const LABELS = { auto: "◐ Auto", light: "☀ Light", dark: "☾ Dark" }

export default class extends Controller {
  connect() { this.refresh() }

  cycle() {
    const root = document.documentElement
    const next = MODES[(MODES.indexOf(root.dataset.mode) + 1) % MODES.length]
    root.dataset.mode = next
    document.cookie = `agentaro_mode=${next}; path=/; max-age=${YEAR}; samesite=lax`
    this.refresh()
  }

  refresh() {
    const mode = document.documentElement.dataset.mode || "auto"
    this.element.textContent = LABELS[mode]
    this.element.title = `Color mode: ${mode} (click to change)`
  }
}
