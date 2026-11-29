import { Controller } from "@hotwired/stimulus"

// Enter wysyla, Shift+Enter nowa linia, podczas kompozycji IME Enter nie wysyla (SPEC 002 G2).
// Esc przerywa trwajaca odpowiedz (SPEC 004 G4).
export default class extends Controller {
  static targets = ["input", "stop"]

  connect() {
    if (this.hasInputTarget && !this.inputTarget.disabled) this.inputTarget.focus()
  }

  keydown(event) {
    if (event.key !== "Enter" || event.shiftKey || event.isComposing) return
    event.preventDefault()
    if (this.inputTarget.disabled || this.inputTarget.value.trim() === "") return
    this.element.requestSubmit()
  }

  escape(event) {
    if (event.key !== "Escape" || !this.hasStopTarget || this.stopTarget.disabled) return
    event.preventDefault()
    this.element.requestSubmit(this.stopTarget)
    this.stopTarget.disabled = true
  }
}
