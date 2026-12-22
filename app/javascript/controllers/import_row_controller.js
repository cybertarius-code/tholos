import { Controller } from "@hotwired/stimulus"

// Fila de un extracto (US-0611): pide el importe en la otra cuenta solo si la
// decisión es una transferencia con una cuenta de otra moneda. Sin JavaScript,
// el campo aparece al guardar la fila, con el error.
export default class extends Controller {
  static targets = ["decision", "counter", "currency"]

  connect() {
    this.toggle(this.currency)
  }

  // Al cambiar de decisión, el importe anterior ya no vale
  change() {
    this.counterTarget.querySelectorAll("input").forEach((field) => { field.value = "" })
    this.toggle(this.currency)
  }

  toggle(currency) {
    this.counterTarget.hidden = !currency
    this.counterTarget.querySelectorAll("input").forEach((field) => {
      field.disabled = !currency
      field.required = Boolean(currency)
    })
    this.currencyTarget.textContent = currency || ""
  }

  get currency() {
    return this.decisionTarget.selectedOptions[0]?.dataset.currency
  }
}
