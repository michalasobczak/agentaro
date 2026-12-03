import { Controller } from "@hotwired/stimulus"
import { Turbo } from "@hotwired/turbo-rails"

// SPEC 011: pin buttons on message blocks and the pins panel beside the thread.
// The panel is replaced by Turbo Streams after every change (also from other tabs); when it
// arrives, the thread's pinned blocks are synced from its data-pinned map.
const VIEW_KEY = "agentaro_pins_view"
const COLLAPSED_KEY = "agentaro_pins_collapsed"
const NARROW = "(max-width: 1199px)"
const PINS_W_KEY = "agentaro_pins_width"
const THREAD_W_KEY = "agentaro_thread_width"
const TAB_KEY = "agentaro_panel_tab" // SPEC 016: Summary or Pinned in a channel

function stored(key) {
  try { return window.localStorage.getItem(key) } catch { return null }
}

function store(key, value) {
  try { window.localStorage.setItem(key, value) } catch { /* private mode: not remembered */ }
}

export default class extends Controller {
  static targets = ["panel"]
  static values = { url: String }

  connect() {
    this.applySize("--pins-w", stored(PINS_W_KEY))
    this.applySize("--thread-w", stored(THREAD_W_KEY))
    this.top = this.element.querySelector(".chat-top")
    if (this.top && window.ResizeObserver) {
      this.resize = new ResizeObserver(() => this.element.style.setProperty("--chat-top-h", `${this.top.offsetHeight}px`))
      this.resize.observe(this.top)
    }
  }

  disconnect() {
    this.resize?.disconnect()
  }

  // Width handle between the chat and the pins panel: resizes the panel while it is shown
  // (the chat takes the rest), otherwise the chat itself. Remembered per browser.
  startResize(event) {
    if (event.button !== 0) return
    event.preventDefault()
    const handle = event.currentTarget
    const columns = handle.parentElement
    const main = columns.querySelector(".chat-main")
    const panelShown = this.hasPanelTarget && !this.panelTarget.classList.contains("empty") &&
      !this.panelTarget.classList.contains("collapsed")
    handle.setPointerCapture(event.pointerId)
    document.body.classList.add("resizing")
    const move = (e) => {
      const box = columns.getBoundingClientRect()
      if (panelShown) {
        this.applySize("--pins-w", Math.min(Math.max(box.right - e.clientX - 20, 260), box.width - 420))
      } else {
        const left = main.getBoundingClientRect().left
        this.applySize("--thread-w", Math.min(Math.max(e.clientX - left, 420), box.width))
      }
    }
    const up = () => {
      handle.removeEventListener("pointermove", move)
      handle.removeEventListener("pointerup", up)
      document.body.classList.remove("resizing")
      const name = panelShown ? "--pins-w" : "--thread-w"
      const value = this.element.style.getPropertyValue(name)
      if (value) store(panelShown ? PINS_W_KEY : THREAD_W_KEY, parseInt(value, 10))
    }
    handle.addEventListener("pointermove", move)
    handle.addEventListener("pointerup", up)
  }

  resetSize() {
    this.element.style.removeProperty("--pins-w")
    this.element.style.removeProperty("--thread-w")
    try {
      window.localStorage.removeItem(PINS_W_KEY)
      window.localStorage.removeItem(THREAD_W_KEY)
    } catch { /* not stored */ }
  }

  applySize(name, px) {
    const value = Math.round(parseInt(px, 10))
    if (value > 0) this.element.style.setProperty(name, `${value}px`)
  }

  panelTargetConnected(panel) {
    panel.dataset.view = stored(VIEW_KEY) === "table" ? "table" : "text"
    panel.dataset.tab = panel.dataset.channel === "true" && stored(TAB_KEY) !== "pinned" ? "summary" : "pinned"
    panel.classList.toggle("collapsed", stored(COLLAPSED_KEY) === "1")
    if (this.drawerOpen) panel.classList.add("drawer-open")
    this.sync(panel)
  }

  // Filled pins in the thread = what the panel lists.
  sync(panel) {
    let pinned = {}
    try { pinned = JSON.parse(panel.dataset.pinned || "{}") } catch { pinned = {} }
    this.element.querySelectorAll(".msg-block").forEach((block) => {
      const id = block.closest("[id^=message_]")?.id.replace("message_", "")
      const pinId = pinned[`${id}:${block.dataset.blockIndex}`]
      block.classList.toggle("pinned", Boolean(pinId))
      if (pinId) block.dataset.pinId = pinId
      else delete block.dataset.pinId
      const button = block.querySelector(".pin-btn")
      if (button) {
        const label = pinId ? "Unpin" : "Pin this paragraph"
        button.title = label
        button.setAttribute("aria-label", label)
      }
    })
  }

  toggle(event) {
    const block = event.target.closest(".msg-block")
    if (!block) return this.togglePanel()
    const messageId = block.closest("[id^=message_]")?.id.replace("message_", "")
    if (block.dataset.pinId) return this.request("DELETE", `${this.urlValue}/${block.dataset.pinId}`)
    const body = new URLSearchParams({ message_id: messageId, block_index: block.dataset.blockIndex })
    this.request("POST", this.urlValue, body)
    if (this.hasPanelTarget) {
      this.showTab("pinned")
      this.expandPanel()
    }
  }

  unpin(event) {
    const id = event.target.closest("[data-pin-id]")?.dataset.pinId
    if (id) this.request("DELETE", `${this.urlValue}/${id}`)
  }

  async request(method, url, body) {
    const response = await fetch(url, {
      method,
      headers: {
        Accept: "text/vnd.turbo-stream.html",
        "X-CSRF-Token": document.querySelector("meta[name=csrf-token]")?.content
      },
      body
    })
    if (response.ok) Turbo.renderStreamMessage(await response.text())
    else window.alert(await response.text())
  }

  jump(event) {
    event.preventDefault()
    const { messageId, blockIndex } = event.currentTarget.dataset
    const message = document.getElementById(`message_${messageId}`)
    const block = message?.querySelector(`.msg-block[data-block-index="${blockIndex}"]`) || message
    if (!block) return
    if (window.matchMedia(NARROW).matches) this.closeDrawer()
    block.scrollIntoView({ behavior: "smooth", block: "center" })
    block.classList.remove("flash")
    void block.offsetWidth // restart the animation
    block.classList.add("flash")
    setTimeout(() => block.classList.remove("flash"), 1800)
  }

  setView(event) {
    const view = event.currentTarget.dataset.view
    store(VIEW_KEY, view)
    if (this.hasPanelTarget) this.panelTarget.dataset.view = view
  }

  // SPEC 016: Summary / Pinned tabs of a channel's panel; remembered per browser.
  setTab(event) {
    this.showTab(event.currentTarget.dataset.tab)
  }

  showTab(tab) {
    if (!this.hasPanelTarget || this.panelTarget.dataset.channel !== "true") return
    store(TAB_KEY, tab)
    this.panelTarget.dataset.tab = tab
  }

  async copy(event) {
    const items = [...this.panelTarget.querySelectorAll(".pins-list .pin")].map((pin) => pin.dataset.markdown)
    const button = event.currentTarget
    try {
      await navigator.clipboard.writeText(items.join("\n\n---\n\n"))
      button.textContent = "Copied"
    } catch {
      button.textContent = "Copy failed"
    }
    setTimeout(() => { button.textContent = "Copy all" }, 1500)
  }

  // Header counter: a drawer on narrow screens, show/hide beside the thread otherwise.
  togglePanel() {
    if (!this.hasPanelTarget) return
    if (window.matchMedia(NARROW).matches) {
      this.drawerOpen ? this.closeDrawer() : this.openDrawer()
    } else {
      this.panelTarget.classList.contains("collapsed") ? this.expandPanel() : this.collapse()
    }
  }

  collapse() {
    if (window.matchMedia(NARROW).matches) return this.closeDrawer()
    store(COLLAPSED_KEY, "1")
    this.panelTarget.classList.add("collapsed")
  }

  expand() {
    this.expandPanel()
  }

  expandPanel() {
    store(COLLAPSED_KEY, "0")
    this.panelTarget.classList.remove("collapsed")
  }

  openDrawer() {
    this.drawerOpen = true
    this.panelTarget.classList.add("drawer-open")
  }

  closeDrawer() {
    this.drawerOpen = false
    this.panelTarget?.classList.remove("drawer-open")
  }
}
