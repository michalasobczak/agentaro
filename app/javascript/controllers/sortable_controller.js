import { Controller } from "@hotwired/stimulus"
import Sortable from "sortablejs"

// SPEC 003: przeciaganie z zapisem kolejnosci. Lista = element kontrolera, elementy = dzieci
// z data-sortable-id. Listy o tej samej wartosci "group" wymieniaja sie elementami
// (projekt do innej grupy). Po upuszczeniu zapisujemy kolejnosc listy docelowej.
export default class extends Controller {
  static values = { url: String, group: String, groupId: Number, handle: String }

  connect() {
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

  disconnect() {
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
      body
    }).then((response) => { if (!response.ok) window.location.reload() })
  }
}
