import { Controller } from "@hotwired/stimulus"
import Sortable from "sortablejs"

// SPEC 003: drag & drop with saved order. List = the controller element, items = children
// with data-sortable-id. Lists with the same "group" value exchange items
// (project to another group). After dropping, the order of the target list is saved.
export default class extends Controller {
  static values = { url: String, group: String, groupId: Number, handle: String }

  connect() {
    // Reconnect after a move (see disconnect): keep the instance that is mid-drag.
    this.sortable = Sortable.get(this.element)
    if (this.sortable) return
    this.sortable = Sortable.create(this.element, {
      group: this.hasGroupValue ? this.groupValue : undefined,
      handle: this.hasHandleValue ? this.handleValue : undefined,
      draggable: "[data-sortable-id]",
      filter: "button, summary, .menu, input",
      preventOnFilter: false,
      animation: 150,
      onEnd: (event) => this.save(event.to)
    })
  }

  // Dragging a group moves its block, and the nested project list with it, in the DOM.
  // Stimulus then disconnects and reconnects that list's controller. Destroying the
  // Sortable there would end the running drag without a drop, and nothing would be saved.
  disconnect() {
    if (this.element.isConnected) return
    this.sortable?.destroy()
  }

  save(list) {
    const target = this.application.getControllerForElementAndIdentifier(list, "sortable") || this
    const ids = [...list.children].filter((el) => el.dataset.sortableId).map((el) => el.dataset.sortableId)
    if (ids.length === 0) return
    const body = new URLSearchParams()
    ids.forEach((id) => body.append("ids[]", id))
    if (target.hasGroupIdValue) body.append("group_id", target.groupIdValue)
    fetch(target.urlValue, {
      method: "PATCH",
      headers: { "X-CSRF-Token": document.querySelector("meta[name=csrf-token]")?.content },
      body,
      keepalive: true // the drop can be followed by a click that navigates away
    }).then((response) => { if (!response.ok) window.location.reload() })
  }
}
