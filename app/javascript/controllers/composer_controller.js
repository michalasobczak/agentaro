import { Controller } from "@hotwired/stimulus"

// Enter wysyla, Shift+Enter nowa linia, podczas kompozycji IME Enter nie wysyla (SPEC 002 G2).
export default class extends Controller {
  static targets = ["input"]

  connect() {
    if (this.hasInputTarget && !this.inputTarget.disabled) this.inputTarget.focus()
  }

  keydown(event) {
    if (event.key !== "Enter" || event.shiftKey || event.isComposing) return
    event.preventDefault()
    if (this.inputTarget.disabled || this.inputTarget.value.trim() === "") return
    this.element.requestSubmit()
  }
}
