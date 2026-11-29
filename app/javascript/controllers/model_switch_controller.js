import { Controller } from "@hotwired/stimulus"

// SPEC 006: switch the CLI and model of a conversation from its header.
// Changing the CLI puts that CLI's remembered default model in the field and saves at once;
// the model field saves on change and suggests models from the CLI.
export default class extends Controller {
  static targets = ["provider", "model", "list"]
  static values = { urlTemplate: String }

  providerChanged() {
    const option = this.providerTarget.selectedOptions[0]
    this.modelTarget.value = option?.dataset.defaultModel || ""
    this.submit()
  }

  async load() {
    const url = this.urlTemplateValue.replace("__KEY__", encodeURIComponent(this.providerTarget.value))
    const response = await fetch(url, { headers: { Accept: "application/json" } })
    if (!response.ok) return
    const data = await response.json()
    this.listTarget.replaceChildren(...data.models.map((name) => {
      const option = document.createElement("option")
      option.value = name
      return option
    }))
  }

  submit() {
    this.element.requestSubmit()
  }
}
