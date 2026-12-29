import { Controller } from "@hotwired/stimulus"
import { openPanel, element } from "grid/menu"
import { get } from "grid/api"

// A link field on a row's page (M14): search the other table's rows by
// title and pick them, as the grid's link editor does, through the same
// endpoint and access check (link_rows). On a phone the search opens as a
// sheet. A picked row becomes a ticked box in the form, saved with it.
export default class extends Controller {
  static targets = [ "chosen" ]
  static values = { url: String, name: String, many: Boolean, table: String, prefix: String }

  open(event) {
    const anchor = event.currentTarget
    openPanel({ anchor, title: `Rows of ${this.tableValue}`, build: (body, popup) => {
      const search = element("input", { type: "search", className: "input", "aria-label": `Search rows of ${this.tableValue} by title`,
        autocomplete: "off", enterkeyhint: "search" })
      const results = element("ul", { className: "popup__list link-picker__results", "aria-live": "polite" })
      let timer, asked = 0
      const find = async () => {
        const ask = ++asked
        const answer = await get(`${this.urlValue}?q=${encodeURIComponent(search.value)}`, { left: () => !this.element.isConnected })
        if (ask !== asked) return
        if (!answer.ok) return results.replaceChildren(element("li", { className: "muted", text: answer.errors.join(" ") }))
        const rows = answer.data.rows
        results.replaceChildren(...rows.map(row => element("li", {}, element("button", {
          type: "button", className: "popup__item", text: row.title || "Untitled",
          "aria-pressed": String(this.isChosen(row.id)),
          onclick: event => {
            this.choose(row)
            // Marked where it is, not drawn again: the button keeps focus, so Escape still closes the panel.
            if (!this.manyValue) popup.close()
            else event.currentTarget.setAttribute("aria-pressed", "true")
          }
        }))))
        if (rows.length === 0) results.append(element("li", { className: "muted", text: "No rows match." }))
      }
      search.addEventListener("input", () => {
        clearTimeout(timer)
        timer = setTimeout(find, 250)
      })
      body.append(search, results)
      find()
    } })
  }

  isChosen(id) {
    return this.boxes.some(box => box.value === String(id) && box.checked)
  }

  get boxes() {
    return [ ...this.chosenTarget.querySelectorAll("input[type=checkbox]") ]
  }

  // Ticks the row (adding its box if it is not listed); for a link to one
  // row, the others are unticked.
  choose(row) {
    if (!this.manyValue) this.boxes.forEach(box => { box.checked = false })
    let box = this.boxes.find(other => other.value === String(row.id))
    if (!box) {
      const id = `${this.prefixValue}_${row.id}`
      box = element("input", { type: "checkbox", name: this.nameValue, value: String(row.id), id, className: "link-chip__check" })
      this.chosenTarget.append(
        element("span", { className: "link-chip field--check" },
          box,
          element("label", { for: id, className: "link-chip__label", text: row.title || "Untitled" })
        )
      )
    }
    box.checked = true
    box.dispatchEvent(new Event("change", { bubbles: true })) // the form saves it (row_form_controller.js)
  }
}
