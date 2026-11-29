import { Controller } from "@hotwired/stimulus"

// SPEC 008: applies the chosen theme / mode to <html> at once (no reload) and stores it in
// cookies so the server renders it on first paint. "auto" is resolved by the inline script in
// the layout (window.agentaroSyncVariant), which also follows OS changes live.
const YEAR = 60 * 60 * 24 * 365

export default class extends Controller {
  static targets = ["mode", "theme", "swatch"]

  connect() { this.refresh() }

  setTheme(event) { this.apply("theme", event.params.value) }

  setMode(event) { this.apply("mode", event.params.value) }

  apply(key, value) {
    const root = document.documentElement
    root.dataset[key] = value
    this.save(key, value)
    if (key === "mode") {
      if (value === "auto") {
        window.agentaroSyncVariant?.()
      } else {
        root.dataset.variant = value
        this.save("variant", value)
      }
    }
    this.refresh()
  }

  save(key, value) {
    document.cookie = `agentaro_${key}=${value}; path=/; max-age=${YEAR}; samesite=lax`
  }

  refresh() {
    const { theme, mode, variant } = document.documentElement.dataset
    this.modeTargets.forEach((b) => b.setAttribute("aria-pressed", b.dataset.themeValueParam === mode))
    this.themeTargets.forEach((b) => b.setAttribute("aria-pressed", b.dataset.themeValueParam === theme))
    this.swatchTargets.forEach((s) => { s.dataset.variant = variant })
  }
}
