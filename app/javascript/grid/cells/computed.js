import { number, currency, percent } from "grid/cells/number"
import text from "grid/cells/text"
import { date, time } from "grid/cells/date"

// Lookups, rollups and formulas: worked out by the server, never typed into
// (no editor). An error shows "Error", with its sentence as the tooltip; a
// value drawn from a table the member may not view shows only that it is
// hidden; a row still being worked out by a background task shows so.
// Otherwise each is drawn like a field of its kind: a rollup and a number
// formula as a number (plain, currency or percent, with its decimal
// places), a date as a date, TRUE and FALSE as words, a list as chips.
function special(el, value, row) {
  if (row?.recalculating) {
    el.classList.add("grid-cell__note")
    el.textContent = "Recalculating…"
    return true
  }
  if (value && typeof value === "object" && !Array.isArray(value) && "error" in value) {
    el.classList.add("grid-cell__error")
    el.textContent = "Error"
    el.title = value.error
    return true
  }
  if (value && typeof value === "object" && !Array.isArray(value) && "hidden" in value) {
    el.classList.add("grid-cell__note")
    el.textContent = value.trashed || "From a table you cannot see"
    return true
  }
  return false
}

function plainText(value) {
  if (value === null || value === undefined) return ""
  if (value && typeof value === "object" && "error" in value) return "Error"
  if (value && typeof value === "object" && "hidden" in value) return ""
  return null
}

// The cell a number of this field is drawn as, by its format option.
function numberCell(field) {
  return { currency, percent }[field.options?.format] || number
}

// What a formula's result type is drawn as.
function kindCell(field) {
  switch (field.options?.result_type) {
    case "number": return numberCell(field)
    case "date": return date
    case "datetime": return time
    default: return text
  }
}

function words(value) {
  if (value === true) return "TRUE"
  if (value === false) return "FALSE"
  return value
}

function chips(el, items, drawItem) {
  items.forEach(item => {
    const chip = document.createElement("span")
    chip.className = "chip"
    if (item && typeof item === "object" && "more" in item) {
      chip.className = "grid-cell__note"
      chip.textContent = `${item.more.toLocaleString()} more`
    } else {
      drawItem(chip, item)
    }
    if (chip.textContent || chip.childNodes.length) el.append(chip)
  })
}

const readOnly = { editor: null, computed: true }

export const formula = {
  ...readOnly,
  align: "start",
  draw(el, value, field, ctx, row) {
    if (special(el, value, row) || value === null || value === undefined) return
    if (Array.isArray(value)) return chips(el, value, (chip, item) => { chip.textContent = String(words(item)) })
    if (typeof value === "boolean") return void (el.textContent = words(value))
    kindCell(field).draw(el, value, field, ctx, row)
  },
  text(value, field, ctx, row) {
    const plain = plainText(value)
    if (plain !== null) return plain
    if (Array.isArray(value)) return value.map(words).join(", ")
    return typeof value === "boolean" ? words(value) : kindCell(field).text(value, field, ctx, row)
  }
}

// A formula giving a number lines up like one (the server names this cell).
export const formulaNumber = { ...formula, align: "end", numeric: true }

export const rollup = {
  ...readOnly,
  align: "end",
  numeric: true,
  draw(el, value, field, ctx, row) {
    if (special(el, value, row) || value === null || value === undefined) return
    if (typeof value === "string") return date.draw(el, value, field, ctx, row)
    numberCell(field).draw(el, value, field, ctx, row)
  },
  text: (value, field, ctx, row) => plainText(value) ?? (typeof value === "string" ? value : numberCell(field).text(value, field, ctx, row))
}

// A lookup's values, each drawn by the looked-up field's own cell (its type
// and options come with the field as options.target).
export function lookupCell(cellFor) {
  const target = field => field.options?.target && { ...field.options.target, key: field.key, options: field.options.target.options || {} }
  return {
    ...readOnly,
    align: "start",
    draw(el, value, field, ctx, row) {
      if (special(el, value, row) || !Array.isArray(value)) return
      const shown = target(field)
      const type = shown ? cellFor(shown) : text
      // A looked-up choice is a name in the lookup's own neutral chip: color means a select's own value.
      const choice = [ "choice", "choices" ].includes(type.editor)
      chips(el, value, (chip, item) => choice ? (chip.textContent = type.text(item, shown, ctx, null)) : type.draw(chip, item, shown || field, ctx, null))
    },
    text: (value, field, ctx) => {
      const plain = plainText(value)
      if (plain !== null) return plain
      const shown = target(field)
      const type = shown ? cellFor(shown) : text
      return (Array.isArray(value) ? value : []).filter(item => !(item && typeof item === "object" && "more" in item))
        .map(item => type.text(item, shown || field, ctx, null)).filter(Boolean).join(", ")
    }
  }
}
