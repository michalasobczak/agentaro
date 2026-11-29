import { Controller } from "@hotwired/stimulus"

// Enter sends, Shift+Enter adds a new line, Enter does not send during IME composition (SPEC 002 G2).
// Esc stops the running answer (SPEC 004 G4). Typing and sending are always possible (SPEC 005).
export default class extends Controller {
  static targets = ["input", "stop"]

  connect() {
    this.inputTarget.focus()
  }

  keydown(event) {
    if (event.key !== "Enter" || event.shiftKey || event.isComposing) return
    event.preventDefault()
    if (this.inputTarget.value.trim() === "") return
    this.element.requestSubmit()
  }

  escape(event) {
    if (event.key !== "Escape" || !this.hasStopTarget || this.stopTarget.disabled) return
    event.preventDefault()
    this.element.requestSubmit(this.stopTarget)
    this.stopTarget.disabled = true
  }

  // Clear the field after sending a message; Stop leaves typed text alone.
  submitted(event) {
    const submitter = event.detail.formSubmission?.submitter
    if (!event.detail.success || submitter?.classList.contains("stop")) return
    this.inputTarget.value = ""
    this.inputTarget.focus()
  }
}
