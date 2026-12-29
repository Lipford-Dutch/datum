import { element, select } from "grid/menu"
import { get } from "grid/api"
import { FormulaEditor } from "grid/formula_editor"

// The options of a field, in the grid's "Add a field" and "Edit field"
// panels: a select's choices; a number's decimal places and a currency's
// symbol; whether a date has a time; and (M6) a link's table, what a lookup
// or rollup reads, the rollup's function, a formula in the formula editor
// and how its numbers show. field is the one being edited, or null for a new
// one. What can be read comes from the server (GET fields/new.json), which
// lists only tables the member may change. left: true once the view is left
// (grid/api).
//
//   const extra = await fieldOptions(container, { tableId, type, name, field, formula })
//   extra.options()  // the options to send, or null when not ready
//   extra.choices()  // a select's being edited: what to send as choices
const COLORS = [ "gray", "red", "orange", "yellow", "green", "blue", "purple", "pink" ]

export async function fieldOptions(container, { tableId, type, name, field = null, formula = "", left }) {
  container.replaceChildren()
  const options = field?.options || {}
  if (type === "single_select" || type === "multi_select") return choiceOptions(container, field)
  if ([ "number", "currency", "percent" ].includes(type)) return numberOptions(container, type, field)
  if (type === "date") return dateOptions(container, field)
  if (type === "formula") return formulaOptions(container, { tableId, name, fieldId: field?.id, text: formula, options, left })
  if (type === "link" && field) return linkOptions(container, options)
  if (![ "link", "lookup", "rollup" ].includes(type)) return { options: () => ({}) }

  const answer = await get(`/pages/${tableId}/fields/new.json`, { left })
  if (!answer.ok) {
    container.append(element("p", { className: "hint", text: answer.errors.join(" ") }))
    return { options: () => null }
  }
  const { tables, links, functions } = answer.data
  if (type === "link") {
    if (!tables.length) {
      container.append(element("p", { className: "hint", text: "There is no table you may change to link to." }))
      return { options: () => null }
    }
    const table = select("Table to link to", tables.map(t => [ t.name || "Untitled", t.id ]), tables[0].id)
    const many = element("input", { type: "checkbox", id: "grid-link-many", checked: true })
    container.append(table, element("label", { className: "field--check", for: "grid-link-many" }, many, " Allow more than one row"))
    return { options: () => ({ table: table.value, many: many.checked }) }
  }

  const pairs = links.flatMap(link => link.fields
    .filter(field => (type === "lookup" ? field.shown : true))
    .map(field => [ `${link.name}: ${field.name}`, `${link.key}:${field.key}`, field.rolled ]))
  if (!pairs.length) {
    container.append(element("p", { className: "hint", text: "Add a link field first: a lookup or rollup reads through one." }))
    return { options: () => null }
  }
  const through = select(type === "lookup" ? "Field to show" : "Field to roll up", pairs.map(([ label, value ]) => [ label, value ]), options.link ? `${options.link}:${options.field}` : pairs[0][1])
  container.append(through)
  if (type === "lookup") return { options: () => ({ through: through.value }) }

  const fn = select("Function", functions.map(f => [ f.label, f.key ]), options.function || "sum")
  container.append(fn)
  if (!field) return { options: () => ({ through: through.value, function: fn.value }) }
  const shown = numbersShown(container, options)
  return { options: () => ({ through: through.value, function: fn.value, ...shown() }) }
}

let count = 0

// A labelled input, as the panels write them.
function labelled(text, input, hint = null) {
  input.id = `field-option-${++count}`
  return element("div", { className: "field" }, element("label", { for: input.id, text }), input, hint && element("p", { className: "hint", text: hint }))
}

function ticked(text, checked) {
  const box = element("input", { type: "checkbox", id: `field-option-${++count}` })
  box.checked = checked
  return { box, line: element("div", { className: "field--check" }, box, element("label", { for: box.id, text })) }
}

// A select's choices: those it has, each with its name and color, and a
// place for new ones, one per line.
function choiceOptions(container, field) {
  const choices = field?.options?.choices || []
  const rows = choices.map(choice => {
    const chip = element("span", { className: `chip chip--option chip--${choice.color}`, "aria-hidden": "true", text: choice.name })
    const name = element("input", { className: "input", "aria-label": `Name of ${choice.name}`, maxlength: 100, value: choice.name })
    const color = select(`Color of ${choice.name}`, COLORS.map(each => [ each[0].toUpperCase() + each.slice(1), each ]), choice.color)
    color.addEventListener("change", () => { chip.className = `chip chip--option chip--${color.value}` })
    const remove = element("button", { type: "button", className: "button button--quiet", "aria-label": `Remove ${choice.name}`, text: "×", onclick: () => {
      rows.splice(rows.indexOf(row), 1)
      const next = row.element.nextElementSibling?.querySelector("input") || added
      row.element.remove()
      next.focus()
    } })
    const row = { id: choice.id, name, color, element: element("div", { className: "popup__row" }, chip, name, color, remove) }
    return row
  })
  const added = element("textarea", { className: "input", rows: 3, placeholder: "To do\nDoing\nDone" })
  container.append(...rows.map(row => row.element),
    labelled(rows.length ? "More choices, one per line" : "Choices, one per line", added, rows.length ? "Renaming a choice keeps it in every row; removing one takes it out of every row." : null))
  const names = () => added.value.split("\n").map(line => line.trim()).filter(Boolean)
  return {
    options: () => ({ choices: names() }),
    choices: () => [ ...rows.filter(row => row.name.value.trim()).map(row => ({ id: row.id, name: row.name.value, color: row.color.value })), ...names() ]
  }
}

function numberOptions(container, type, field) {
  const options = field?.options || {}
  const symbol = type === "currency" ? element("input", { className: "input input--short", maxlength: 5, value: options.symbol ?? "$" }) : null
  const decimals = element("input", { type: "number", className: "input input--short", min: 0, max: 10, value: options.decimals ?? (type === "currency" ? 2 : "") })
  if (symbol) container.append(labelled("Currency symbol", symbol))
  container.append(labelled("Decimal places", decimals, field ? "Every value is rounded to fewer places. The change log keeps the old values." : "Values are rounded to these places. Empty: kept as entered."))
  return { options: () => ({ decimals: decimals.value, ...(symbol && { symbol: symbol.value }) }) }
}

function dateOptions(container, field) {
  const timed = field?.options?.include_time === true
  const { box, line } = ticked("Include a time", timed)
  container.append(line)
  if (timed) container.append(element("p", { className: "hint", text: "Without it, every value keeps only its day. The change log keeps the old values." }))
  return { options: () => ({ include_time: box.checked }) }
}

function linkOptions(container, options) {
  const { box, line } = ticked("Allow more than one row", options.many !== false)
  container.append(line)
  return { options: () => ({ many: box.checked }) }
}

// How a rollup's or a formula's numbers show.
function numbersShown(container, options) {
  const format = select("Show numbers as", [ [ "Number", "number" ], [ "Currency", "currency" ], [ "Percent", "percent" ] ], options.format || "number")
  const decimals = element("input", { type: "number", className: "input input--short", min: 0, max: 10, "aria-label": "Decimal places", placeholder: "Decimal places", value: options.decimals ?? "" })
  container.append(element("div", { className: "popup__form" }, format, decimals))
  return () => ({ format: format.value, decimals: decimals.value })
}

function formulaOptions(container, { tableId, name, fieldId = null, text = "", options = {}, left }) {
  const editor = new FormulaEditor(container, { tableId, fieldId, name, left })
  editor.input.value = text
  const shown = numbersShown(container, options)
  return { editor, options: () => ({ formula: editor.text, ...shown() }) }
}

export { formulaOptions }
