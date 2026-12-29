import { get } from "grid/api"

// The formula editor, in the grid's panels and in the field form: the
// formula in the formula type style, the table's fields and the functions
// to insert (each function with its one-line help from docs/FORMULAS.md,
// sent by the server), a preview of the result for the first rows, and the
// engine's sentence as the member types, with the place it points at marked.
//
//   new FormulaEditor(container, { tableId, fieldId, name, input, left })
//
// left answers true once the page it is on was left (grid/api).
// input: a textarea to use (the field form's); otherwise one is made.
// The editor checks the text on the server (Pages::FormulasController);
// nothing here parses formulas.
let editors = 0

function element(tag, attributes = {}, ...children) {
  const el = document.createElement(tag)
  Object.entries(attributes).forEach(([ key, value ]) => {
    if (value === null || value === undefined || value === false) return
    if (key === "className") el.className = value
    else if (key === "text") el.textContent = value
    else el.setAttribute(key, value === true ? "" : value)
  })
  el.append(...children)
  return el
}

// A field name as written in braces.
const braced = name => `{${name.replace(/[{}\\]/g, char => `\\${char}`)}}`

export class FormulaEditor {
  constructor(container, { tableId, fieldId = null, name = () => "", input = null, left }) {
    this.tableId = tableId
    this.fieldId = fieldId
    this.name = name
    this.left = left
    const id = `formula-editor-${++editors}`
    this.input = input || element("textarea", { className: "input formula-editor__input", rows: 3, "aria-label": "Formula", spellcheck: "false" })
    this.input.classList.add("formula-editor__input")
    this.input.setAttribute("spellcheck", "false")
    this.input.setAttribute("aria-describedby", `${id}-status`)
    this.status = element("div", { className: "formula-editor__status", id: `${id}-status`, role: "status", "aria-live": "polite" })
    this.help = element("p", { className: "hint formula-editor__help", id: `${id}-help` })
    this.fieldList = element("div", { className: "formula-editor__list", role: "group", "aria-label": "Fields to insert" })
    this.functionList = element("div", { className: "formula-editor__list", role: "group", "aria-label": "Functions to insert" })
    this.preview = element("table", { className: "formula-editor__preview", "aria-label": "Preview of the first rows" })
    const lists = element("div", { className: "formula-editor__lists" },
      element("div", {}, element("p", { className: "label", text: "Fields" }), this.fieldList),
      element("div", {}, element("p", { className: "label", text: "Functions" }), this.functionList))
    this.element = element("div", { className: "formula-editor" })
    if (!input) this.element.append(this.input)
    else input.after(this.element)
    this.element.append(this.status, lists, this.help, this.preview)
    container?.append?.(this.element)

    this.input.addEventListener("input", () => this.soon())
    this.check(true)
  }

  get text() {
    return this.input.value
  }

  // True when the last check found nothing wrong.
  get valid() {
    return this.ok === true
  }

  soon() {
    clearTimeout(this.timer)
    this.timer = setTimeout(() => this.check(false), 250)
  }

  async check(catalog) {
    const asked = (this.asked = (this.asked || 0) + 1)
    const params = new URLSearchParams({ text: this.text, name: this.name() || "" })
    if (this.fieldId) params.set("field", this.fieldId)
    if (catalog) params.set("catalog", "1")
    const answer = await get(`/pages/${this.tableId}/formula.json?${params}`, { left: this.left })
    if (asked !== this.asked || !answer.ok) return
    const data = answer.data
    if (catalog) this.fillLists(data)
    this.ok = data.ok
    this.showStatus(data)
    this.showPreview(data.preview || [])
  }

  showStatus(data) {
    this.status.replaceChildren()
    this.input.toggleAttribute("aria-invalid", !data.ok && this.text.trim() !== "")
    if (data.ok) {
      this.status.className = "formula-editor__status hint"
      this.status.textContent = `Gives ${{ number: "a number", text: "text", boolean: "TRUE or FALSE", date: "a date", datetime: "a date and time", list: "a list" }[data.result_type] || "a value"}.`
      return
    }
    if (this.text.trim() === "") {
      this.status.className = "formula-editor__status hint"
      this.status.textContent = "Write a formula, such as {Qty} * {Price}."
      return
    }
    this.status.className = "formula-editor__status formula-editor__status--error"
    this.status.append(element("span", { text: data.error.message }))
    const position = data.error.position
    if (position) {
      // The text with the place the sentence points at marked.
      const at = Math.min(position - 1, this.text.length)
      const shown = element("code", { className: "formula-editor__marked", "aria-hidden": "true" },
        this.text.slice(0, at), element("mark", { text: this.text.slice(at, at + 1) || " " }), this.text.slice(at + 1))
      this.status.append(shown)
    }
  }

  showPreview(rows) {
    this.preview.replaceChildren()
    if (!rows.length) return
    this.preview.append(element("caption", { className: "label", text: "First rows" }))
    rows.forEach(row => {
      const value = element("td", { text: row.value || "" })
      if (row.error) value.title = row.error
      this.preview.append(element("tr", {}, element("th", { scope: "row", text: row.title || "Untitled" }), value))
    })
  }

  fillLists({ fields = [], functions = [] }) {
    this.fieldList.replaceChildren(...fields.map(field =>
      element("button", { type: "button", className: "button button--quiet formula-editor__insert", text: field.name })))
    this.fieldList.querySelectorAll("button").forEach((button, index) =>
      button.addEventListener("click", () => this.insert(braced(fields[index].name))))
    this.functionList.replaceChildren(...functions.map(fn =>
      element("button", { type: "button", className: "button button--quiet formula-editor__insert", text: fn.name, "aria-describedby": this.help.id })))
    this.functionList.querySelectorAll("button").forEach((button, index) => {
      const fn = functions[index]
      const describe = () => { this.help.textContent = fn.help || "" }
      button.addEventListener("focus", describe)
      button.addEventListener("pointerenter", describe)
      button.addEventListener("click", () => this.insert(`${fn.name}(`, ")"))
    })
  }

  // Puts text at the caret (and after, closing it), then checks again.
  insert(before, after = "") {
    const start = this.input.selectionStart ?? this.text.length
    const end = this.input.selectionEnd ?? start
    const chosen = this.text.slice(start, end)
    this.input.setRangeText(before + chosen + after, start, end, "end")
    if (after) this.input.setSelectionRange(start + before.length + chosen.length, start + before.length + chosen.length)
    this.input.focus()
    this.soon()
  }
}
