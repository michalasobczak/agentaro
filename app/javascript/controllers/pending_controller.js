import { Controller } from "@hotwired/stimulus"
import { Turbo } from "@hotwired/turbo-rails"

// Safety net: every broadcast replaces the element (new connect = new timer).
// If nothing arrives for 20 s, reload the page - the database state is the source of truth.
export default class extends Controller {
  connect() {
    this.timer = setTimeout(() => Turbo.visit(window.location.href, { action: "replace" }), 20000)
  }

  disconnect() {
    clearTimeout(this.timer)
  }
}
