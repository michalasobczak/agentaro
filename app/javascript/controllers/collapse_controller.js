import { Controller } from "@hotwired/stimulus"

// SPEC 003 G1: zwijanie grupy/projektu; stan zapisywany w bazie w tle.
export default class extends Controller {
  static values = { url: String }

  toggle(event) {
    event.preventDefault()
    event.stopPropagation()
    const collapsed = this.element.classList.toggle("collapsed")
    fetch(this.urlValue, {
      method: "PATCH",
      headers: { "X-CSRF-Token": document.querySelector("meta[name=csrf-token]")?.content },
      body: new URLSearchParams({ collapsed: String(collapsed) })
    })
  }
}
