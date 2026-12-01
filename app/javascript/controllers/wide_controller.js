import { Controller } from "@hotwired/stimulus"

// Conversation at full width: thread, labels and composer fill the column and an open pins panel is
// folded to its strip (opened again when going back). Stored in a cookie so the server renders it
// on first paint.
const YEAR = 60 * 60 * 24 * 365
const FOLDED_KEY = "agentaro_wide_folded_pins"

export default class extends Controller {
  toggle() {
    const root = document.documentElement
    const wide = root.dataset.wide !== "1"
    if (wide) root.dataset.wide = "1"
    else delete root.dataset.wide
    document.cookie = `agentaro_wide=${wide ? "1" : "0"}; path=/; max-age=${YEAR}; samesite=lax`
    this.foldPins(wide)
  }

  foldPins(wide) {
    const chat = this.element.closest("[data-controller~=pins]")
    const pins = chat && this.application.getControllerForElementAndIdentifier(chat, "pins")
    const panel = chat?.querySelector(".pins-panel")
    if (!pins || !panel) return
    try {
      if (wide && !panel.classList.contains("collapsed") && !panel.classList.contains("empty")) {
        pins.collapse()
        localStorage.setItem(FOLDED_KEY, "1")
      } else if (!wide && localStorage.getItem(FOLDED_KEY) === "1") {
        localStorage.removeItem(FOLDED_KEY)
        pins.expandPanel()
      }
    } catch (_) {}
  }
}
