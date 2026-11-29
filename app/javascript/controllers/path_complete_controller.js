import { Controller } from "@hotwired/stimulus"

// Dopelnianie sciezki katalogu (SPEC 004 G6): lista podpowiedzi w trakcie pisania,
// Tab dopelnia do najdluzszego wspolnego prefiksu, jak w powloce. "~" = katalog domowy.
export default class extends Controller {
  static targets = ["input", "list"]
  static values = { url: String }

  connect() {
    this.paths = []
    this.home = null
  }

  input() {
    clearTimeout(this.timer)
    this.timer = setTimeout(() => this.fetch(), 120)
  }

  // Decyzja synchroniczna na podstawie podpowiedzi pobranych w trakcie pisania:
  // gdy nie ma czego dopelnic, Tab dziala normalnie (przejscie do nastepnego pola).
  keydown(event) {
    if (event.key !== "Tab" || event.shiftKey || !this.inputTarget.value) return
    const typed = this.expandHome(this.inputTarget.value)
    const matches = this.paths.filter((p) => p.toLowerCase().startsWith(typed.toLowerCase()))
    if (matches.length === 0) return

    const completed = matches.length === 1 ? matches[0] + "/" : this.commonPrefix(matches)
    if (completed.length < typed.length || completed === this.inputTarget.value) return
    event.preventDefault()
    this.inputTarget.value = completed
    this.fetch()
  }

  async fetch() {
    const q = this.inputTarget.value
    const response = await fetch(`${this.urlValue}?q=${encodeURIComponent(q)}`, { headers: { Accept: "application/json" } })
    if (!response.ok) return
    const data = await response.json()
    this.home = data.home
    this.paths = data.paths
    this.listTarget.replaceChildren(...this.paths.map((path) => {
      const option = document.createElement("option")
      option.value = path
      return option
    }))
  }

  expandHome(value) {
    if (this.home && (value === "~" || value.startsWith("~/"))) return this.home + value.slice(1)
    return value
  }

  commonPrefix(items) {
    return items.reduce((prefix, item) => {
      let i = 0
      while (i < prefix.length && i < item.length && prefix[i].toLowerCase() === item[i].toLowerCase()) i++
      return item.slice(0, i)
    })
  }
}
