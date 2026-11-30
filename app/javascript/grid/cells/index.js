import text from "grid/cells/text"
import longText from "grid/cells/long_text"
import { number, currency, percent, autonumber } from "grid/cells/number"
import checkbox from "grid/cells/checkbox"
import { date, time } from "grid/cells/date"
import { singleSelect, multiSelect } from "grid/cells/select"
import person from "grid/cells/person"
import attachment from "grid/cells/attachment"
import link from "grid/cells/link"
import { formula, formulaNumber, rollup, lookupCell } from "grid/cells/computed"

// The cell registry: how each field type is drawn, copied and edited in the
// grid. A field names its cell type (field.cell, from Field::Type.cell); a
// new type (M6: link, lookup, rollup, formula) is a new module registered
// here, and the grid's core does not change.
//
// A cell type is { draw(el, value, field, ctx, row), text(value, field, ctx),
// editor, align, numeric, groupName? }: draw fills an empty element, text is
// what copying gives (and what pasting it back casts from), editor names the
// editor in grid/editors (null: not editable; "toggle": no editor, Space
// flips it), and groupName, when a type has it, names a group heading.
const cells = {
  text, long_text: longText, url: text, email: text, phone: text,
  number, currency, percent, autonumber,
  checkbox, date, created_time: time, updated_time: time,
  single_select: singleSelect, multi_select: multiSelect, person, attachment,
  link, rollup, formula, formula_number: formulaNumber
}
cells.lookup = lookupCell(field => cellFor(field))

export function registerCell(name, cell) {
  cells[name] = cell
}

export function cellFor(field) {
  return cells[field.cell] || cells[field.type] || cells.text
}
