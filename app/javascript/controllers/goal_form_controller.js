import { Controller } from "@hotwired/stimulus"

// Formulario de metas (US-0401): enseña la ayuda del tipo elegido. Sin
// JavaScript se ven todas las ayudas.
export default class extends Controller {
  static targets = ["kind", "section"]

  connect() {
    this.update()
  }

  update() {
    const kind = this.kindTargets.find((input) => input.checked)?.value
    if (!kind) return

    this.sectionTargets.forEach((section) => {
      const visible = section.dataset.kinds.split(" ").includes(kind)
      section.hidden = !visible
      section.querySelectorAll("input, select, textarea").forEach((field) => { field.disabled = !visible })
    })
  }
}
