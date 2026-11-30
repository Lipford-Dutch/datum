import { Controller } from "@hotwired/stimulus"

// The rule builder (M12): shows the controls for the trigger and the action
// chosen, offers only the operators the chosen field's type declares, hides
// the value for one that compares with nothing, and suggests a select's
// choices. Hidden controls are disabled, so they send nothing; without this
// controller every part shows and the server reads only the chosen ones.
const NO_VALUE = [ "is_empty", "is_not_empty", "is_error" ]

export default class extends Controller {
  static targets = [ "trigger", "action", "part", "field", "op", "value" ]

  connect() {
    this.operators = Array.from(this.opTarget.options).map((option) => [ option.value, option.text ])
    this.refresh()
  }

  refresh() {
    const chosen = [ this.triggerTarget.value, this.actionTarget.value ]
    this.partTargets.forEach((part) => {
      const on = chosen.includes(part.dataset.for)
      part.hidden = !on
      part.querySelectorAll("input, select, textarea").forEach((control) => { control.disabled = !on })
    })
    this.fitOperators()
  }

  fitOperators() {
    const option = this.fieldTarget.selectedOptions[0]
    const ops = (option?.dataset.operators || "").split(" ").filter(Boolean)
    const chosen = this.opTarget.value
    const offered = this.operators.filter(([ value ]) => ops.length === 0 || ops.includes(value))
    this.opTarget.replaceChildren(...offered.map(([ value, text ]) => new Option(text, value, false, value === chosen)))
    if (!offered.some(([ value ]) => value === chosen) && offered.length) this.opTarget.value = offered[0][0]

    const needsValue = !NO_VALUE.includes(this.opTarget.value)
    this.valueTarget.hidden = !needsValue
    this.valueTarget.disabled = !needsValue || this.fieldTarget.disabled
    if (option?.dataset.choices) this.valueTarget.setAttribute("list", option.dataset.choices)
    else this.valueTarget.removeAttribute("list")
  }
}
