import { Controller } from "@hotwired/stimulus"

// Trzyma widok na dole watku, dopoki uzytkownik sam nie przewinie w gore.
export default class extends Controller {
  connect() {
    this.stick = true
    this.onScroll = () => {
      const el = this.element
      this.stick = el.scrollHeight - el.scrollTop - el.clientHeight < 80
    }
    this.element.addEventListener("scroll", this.onScroll)
    this.observer = new MutationObserver(() => { if (this.stick) this.toBottom() })
    this.observer.observe(this.element, { childList: true, subtree: true, characterData: true })
    this.toBottom()
  }

  disconnect() {
    this.observer?.disconnect()
    this.element.removeEventListener("scroll", this.onScroll)
  }

  toBottom() {
    this.element.scrollTop = this.element.scrollHeight
  }
}
