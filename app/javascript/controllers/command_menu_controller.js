import { Controller } from "@hotwired/stimulus"

// SPEC 010 G4: "/" at the start of the composer lists channel commands, "@" lists participants.
// Arrows move, Tab/Enter choose, Esc closes. While the menu is open these keys do not reach
// the composer (Enter does not send, Esc does not stop the answer).
export default class extends Controller {
  static targets = ["input", "menu"]
  static values = { commands: Array, handles: Array }

  connect() {
    this.items = []
    this.index = 0
  }

  update() {
    const input = this.inputTarget
    const before = input.value.slice(0, input.selectionStart)
    const command = before.match(/^\/([\w-]*)$/)
    const mention = before.match(/(^|\s)@([\w-]*)$/)
    if (command) {
      const q = command[1].toLowerCase()
      this.show(this.commandsValue
        .filter((c) => [c.label, ...c.aliases].some((name) => name.slice(1).startsWith(q)))
        .map((c) => ({ insert: c.hint ? `${c.label} ` : c.label, label: c.label,
                       extra: [c.aliases.join(" "), c.hint].filter(Boolean).join("  "), desc: c.description,
                       from: 0 })))
    } else if (mention) {
      const q = mention[2].toLowerCase()
      const from = before.length - q.length - 1
      this.show(this.handlesValue
        .filter((h) => h.handle.startsWith(q))
        .map((h) => ({ insert: `@${h.handle} `, label: `@${h.handle}`, extra: "", desc: h.label, from })))
    } else {
      this.hide()
    }
  }

  keydown(event) {
    if (this.menuTarget.hidden || this.items.length === 0) return
    const keys = { ArrowDown: 1, ArrowUp: -1 }
    if (event.key in keys) {
      this.index = (this.index + keys[event.key] + this.items.length) % this.items.length
      this.render()
    } else if ((event.key === "Enter" && !event.shiftKey && !event.isComposing) || event.key === "Tab") {
      this.choose(this.items[this.index])
    } else if (event.key === "Escape") {
      this.hide()
    } else {
      return
    }
    event.preventDefault()
    event.stopImmediatePropagation()
    event.stopPropagation()
  }

  pick(event) {
    event.preventDefault()
    this.choose(this.items[Number(event.currentTarget.dataset.index)])
  }

  choose(item) {
    const input = this.inputTarget
    const end = input.selectionStart
    input.value = input.value.slice(0, item.from) + item.insert + input.value.slice(end)
    const caret = item.from + item.insert.length
    input.setSelectionRange(caret, caret)
    input.focus()
    this.hide()
  }

  show(items) {
    this.items = items
    this.index = 0
    if (items.length === 0) return this.hide()
    this.render()
    this.menuTarget.hidden = false
  }

  hide() {
    this.items = []
    this.menuTarget.hidden = true
  }

  render() {
    this.menuTarget.replaceChildren(...this.items.map((item, i) => {
      const row = document.createElement("div")
      row.className = `command-item${i === this.index ? " active" : ""}`
      row.dataset.index = i
      row.dataset.action = "mousedown->command-menu#pick"
      for (const [cls, text] of [["cmd", item.label], ["hint-arg", item.extra], ["desc", item.desc]]) {
        if (!text) continue
        const span = document.createElement("span")
        span.className = cls
        span.textContent = text
        row.append(span)
      }
      return row
    }))
  }
}
