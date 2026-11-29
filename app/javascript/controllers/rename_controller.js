import { Controller } from "@hotwired/stimulus"
import { Turbo } from "@hotwired/turbo-rails"

// SPEC 003: zmiana nazwy rozmowy z menu "⋯".
export default class extends Controller {
  static values = { url: String, title: String }

  async rename(event) {
    event.preventDefault()
    const title = window.prompt("Nowa nazwa rozmowy (puste = automatyczna)", this.titleValue)
    if (title === null) return
    const body = new URLSearchParams({ "conversation[title]": title })
    await fetch(this.urlValue, {
      method: "PATCH",
      headers: { "X-CSRF-Token": document.querySelector("meta[name=csrf-token]")?.content },
      body
    })
    Turbo.visit(window.location.href, { action: "replace" })
  }
}
