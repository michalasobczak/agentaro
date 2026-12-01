import { Controller } from "@hotwired/stimulus"

// Hides / shows the sidebar on wide screens. Stored in a cookie so the server renders the same
// state on the next page (no flash); phones keep the off-canvas drawer.
const YEAR = 60 * 60 * 24 * 365

export default class extends Controller {
  toggle() {
    const root = document.documentElement
    const closed = root.dataset.sidebar !== "closed"
    if (closed) root.dataset.sidebar = "closed"
    else delete root.dataset.sidebar
    document.cookie = `agentaro_sidebar=${closed ? "closed" : "open"}; path=/; max-age=${YEAR}; samesite=lax`
  }
}
