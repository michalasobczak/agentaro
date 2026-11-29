import { Controller } from "@hotwired/stimulus"
import { Turbo } from "@hotwired/turbo-rails"

// Siatka bezpieczenstwa: kazdy broadcast podmienia element (nowy connect = nowy licznik).
// Jesli przez 20 s nic nie przyszlo, przeladuj strone - stan z bazy jest zrodlem prawdy.
export default class extends Controller {
  connect() {
    this.timer = setTimeout(() => Turbo.visit(window.location.href, { action: "replace" }), 20000)
  }

  disconnect() {
    clearTimeout(this.timer)
  }
}
