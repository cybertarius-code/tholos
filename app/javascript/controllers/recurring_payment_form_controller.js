import { Controller } from "@hotwired/stimulus"

// Formulario de pagos recurrentes (US-0201): según el tipo (Gasto, Ingreso o
// Transferencia) muestra la cuenta destino, la categoría y factura/suscripción,
// y deja en la categoría solo los grupos de ese tipo. Lo oculto se desactiva
// para que no se envíe; sin JavaScript se ve todo y el modelo descarta lo que
// el tipo no admite.
export default class extends Controller {
  static targets = ["flow", "category", "section"]

  connect() {
    this.update()
  }

  update() {
    const flow = this.flowTargets.find((input) => input.checked)?.value
    if (!flow) return

    this.sectionTargets.forEach((section) => {
      const visible = section.dataset.flows.split(" ").includes(flow)
      section.hidden = !visible
      section.querySelectorAll("input, select, textarea").forEach((field) => { field.disabled = !visible })
    })
    this.filterCategories(flow)
  }

  filterCategories(flow) {
    if (!this.hasCategoryTarget) return

    let selectedHidden = false
    this.categoryTarget.querySelectorAll("optgroup").forEach((group) => {
      const hidden = group.dataset.kind !== flow
      group.hidden = hidden
      group.disabled = hidden
      if (hidden && group.querySelector("option:checked")) selectedHidden = true
    })
    if (selectedHidden) this.categoryTarget.value = ""
  }
}
