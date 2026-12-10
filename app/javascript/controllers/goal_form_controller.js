import { Controller } from "@hotwired/stimulus"

// Formulario de metas (US-0401, US-0402):
// - enseña la ayuda del tipo elegido y, salvo en las huchas, la fuente del
//   progreso;
// - con la fuente "cuenta", el selector de cuenta con solo el grupo que pide
//   la dirección (amortizar: tarjetas y préstamos; el resto: activo);
// - al editar, avisa si se cambia la fuente guardada.
// Lo oculto se desactiva para que no se envíe; sin JavaScript se ve todo y el
// modelo valida.
export default class extends Controller {
  static targets = ["kind", "section", "source", "accountField", "account", "sourceWarning"]

  connect() {
    this.update()
  }

  update() {
    const kind = this.kindTargets.find((input) => input.checked)?.value
    if (!kind) return

    this.sectionTargets.forEach((section) => this.toggle(section, section.dataset.kinds.split(" ").includes(kind)))

    const source = this.sourceTargets.find((input) => input.checked)?.value
    const linked = kind !== "sinking_fund" && source === "account"
    if (this.hasAccountFieldTarget) this.toggle(this.accountFieldTarget, linked)
    this.filterAccounts(kind === "debt_payoff" ? "pay_down" : "build_up")
    this.warn(kind === "sinking_fund" ? "contributions" : source)
  }

  toggle(element, visible) {
    element.hidden = !visible
    element.querySelectorAll("input, select, textarea").forEach((field) => { field.disabled = !visible })
  }

  filterAccounts(direction) {
    if (!this.hasAccountTarget) return

    let selectedHidden = false
    this.accountTarget.querySelectorAll("optgroup").forEach((group) => {
      const hidden = group.dataset.direction !== direction
      group.hidden = hidden
      group.disabled = hidden
      if (hidden && group.querySelector("option:checked")) selectedHidden = true
    })
    if (selectedHidden) this.accountTarget.value = ""
  }

  warn(source) {
    if (!this.hasSourceWarningTarget) return

    const warning = this.sourceWarningTarget
    const text = source === warning.dataset.original ? "" :
      (source === "account" ? warning.dataset.toAccount : warning.dataset.toContributions)
    warning.textContent = text
    warning.hidden = !text
  }
}
