import { Controller } from "@hotwired/stimulus"

// Transferencia (US-0611): el importe de llegada solo se pide si las dos
// cuentas tienen distinta moneda. Oculto, se desactiva para que no se envíe;
// sin JavaScript se ve siempre y el modelo lo descarta con la misma moneda.
export default class extends Controller {
  static targets = ["from", "to", "received", "fromCurrency", "toCurrency"]

  connect() {
    this.update()
  }

  update() {
    const from = this.currencyOf(this.fromTarget)
    const to = this.currencyOf(this.toTarget)
    const visible = Boolean(from && to && from !== to)

    this.receivedTarget.hidden = !visible
    this.receivedTarget.querySelectorAll("input").forEach((field) => {
      field.disabled = !visible
      field.required = visible
    })
    this.fromCurrencyTargets.forEach((element) => { element.textContent = visible ? ` (${from})` : "" })
    this.toCurrencyTargets.forEach((element) => { element.textContent = visible ? ` (${to})` : "" })
  }

  currencyOf(select) {
    return select.selectedOptions[0]?.dataset.currency
  }
}
