import { element, select } from "grid/menu"
import { get } from "grid/api"
import { FormulaEditor } from "grid/formula_editor"

// The options a new link, lookup, rollup or formula needs, in the grid's
// "Add a field" panel (M6): the table to link to; the link and the field to
// read through; the rollup's function; the formula, in the formula editor,
// and how its numbers show. What can be chosen comes from the server
// (GET fields/new.json), which lists only tables the member may change.
//
//   const extra = await fieldOptions(container, { tableId, type, name })
//   extra.options()  // the options to send, or null when not ready
export async function fieldOptions(container, { tableId, type, name }) {
  container.replaceChildren()
  if (![ "link", "lookup", "rollup", "formula" ].includes(type)) return { options: () => ({}) }
  if (type === "formula") return formulaOptions(container, { tableId, name })

  const answer = await get(`/pages/${tableId}/fields/new.json`)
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
  const through = select(type === "lookup" ? "Field to show" : "Field to roll up", pairs.map(([ label, value ]) => [ label, value ]), pairs[0][1])
  container.append(through)
  if (type === "lookup") return { options: () => ({ through: through.value }) }

  const fn = select("Function", functions.map(f => [ f.label, f.key ]), "sum")
  container.append(fn)
  return { options: () => ({ through: through.value, function: fn.value }) }
}

function formulaOptions(container, { tableId, name, fieldId = null, text = "", options = {} }) {
  const editor = new FormulaEditor(container, { tableId, fieldId, name })
  editor.input.value = text
  const format = select("Show numbers as", [ [ "Number", "number" ], [ "Currency", "currency" ], [ "Percent", "percent" ] ], options.format || "number")
  const decimals = element("input", { type: "number", className: "input input--short", min: 0, max: 10, "aria-label": "Decimal places", placeholder: "Decimal places", value: options.decimals ?? "" })
  container.append(element("div", { className: "popup__form" }, format, decimals))
  return { editor, options: () => ({ formula: editor.text, format: format.value, decimals: decimals.value }) }
}

export { formulaOptions }
