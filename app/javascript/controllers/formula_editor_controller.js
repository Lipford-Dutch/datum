import { Controller } from "@hotwired/stimulus"
import { FormulaEditor } from "grid/formula_editor"

// The formula editor in the field form (the table's field list): the same
// editor as the grid's panels, around the form's own textarea.
export default class extends Controller {
  static targets = [ "input" ]
  static values = { table: Number, field: Number }

  connect() {
    const form = this.element.closest("form")
    const name = () => form?.querySelector("[name='field[name]']")?.value || ""
    this.editor = new FormulaEditor(null, { tableId: this.tableValue, fieldId: this.fieldValue || null, name, input: this.inputTarget, left: () => !this.element.isConnected })
  }
}
