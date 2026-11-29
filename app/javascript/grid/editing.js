import { cellFor } from "grid/cells"
import { editorFor } from "grid/editors"
import { send } from "grid/api"
import { ROW_HEIGHT } from "grid/constants"

// Editing cells, mixed into Grid. A save shows at once, is written through
// the row's values endpoint with the value the member started from
// (expected), and goes back, with the server's sentence beside the cell,
// when it is refused. While a cell is being edited, a change to it from
// someone else is held, not drawn under the cursor; it is offered when the
// member finishes.

// A grid value as stored: blank, false and an empty list are all "nothing".
export function stored(value) {
  if (value === false || value === "" || value === undefined) return null
  if (Array.isArray(value) && value.length === 0) return null
  return value
}

export default {
  activeField() {
    return this.columns.list[this.active.c]?.field
  },

  isToggle() {
    const field = this.activeField()
    return Boolean(field && this.active.r >= 0 && cellFor(field).editor === "toggle")
  },

  // Opens the active cell's editor (initial: the key that was typed). False
  // when the cell cannot be edited.
  startEdit(initial) {
    if (!this.editable || this.active.r < 0) return false
    const row = this.rowAt(this.active.r)
    const field = this.activeField()
    if (!row || !field) return false
    const type = cellFor(field)
    if (field.system || !type.editor) {
      this.showProblem(row.id, field.key, `${field.name} is set by datum and cannot be changed.`)
      return false
    }
    if (type.editor === "toggle") {
      if (initial === undefined) this.toggle()
      return initial === undefined
    }

    const cell = this.activeCell()
    const column = this.columns.list[this.active.c]
    const Editor = editorFor(type.editor)
    const left = this.active.c < this.columns.frozen ? this.viewport.scrollLeft + column.left : column.left
    this.editing = { rowId: row.id, key: field.key, start: row.values[field.key], line: this.active.r, c: this.active.c }
    this.editor = new Editor({
      layer: this.layer,
      box: { top: this.active.r * ROW_HEIGHT, left, width: column.width, height: ROW_HEIGHT },
      field, value: row.values[field.key], initial, ctx: this.ctx,
      onDone: result => this.finishEdit(result)
    })
    cell?.classList.add("grid-cell--editing")
    this.editor.focus()
    return true
  },

  finishEdit(result) {
    const { rowId, key, start, held, line, c } = this.editing
    this.editor.destroy()
    this.editor = null
    this.editing = null
    this.active = { r: line, c }
    this.anchor = { ...this.active }
    if (result.commit && JSON.stringify(stored(result.value)) !== JSON.stringify(stored(start))) {
      this.saveCell(rowId, key, result.raw, { start, shown: result.value, held })
    } else if (held !== undefined) {
      this.applyValue(rowId, key, held.value, { flash: true })
    } else {
      this.redrawRow(rowId)
    }
    const moves = { down: [ 1, 0 ], right: [ 0, 1 ], left: [ 0, -1 ] }
    const [ dr, dc ] = moves[result.move] || [ 0, 0 ]
    this.moveTo(line + dr, c + dc)
  },

  // Writes one cell. start: the value the member began from (sent as
  // expected, so a change someone else made first answers 409); shown: what
  // the cell shows until the server answers.
  async saveCell(rowId, key, raw, { start, shown, held, expected = true }) {
    const row = this.source.find(rowId)
    const field = this.fields.find(f => f.key === key)
    if (!row || !field) return
    const before = row.values[key]
    this.refused.delete(`${rowId}:${key}`)
    this.applyValue(rowId, key, shown)
    const body = { values: { [key]: raw } }
    if (expected) body.expected = { [key]: stored(start) }
    const answer = await send("PATCH", `/pages/${rowId}/values`, body)
    if (answer.ok) {
      this.applyRow(answer.data.row)
      return
    }

    this.applyValue(rowId, key, held ? held.value : before)
    const keepMine = answer.status === 409
      ? { label: "Keep mine", action: () => this.saveCell(rowId, key, raw, { start, shown, expected: false }) }
      : null
    this.showProblem(rowId, key, answer.errors.join(" "), keepMine)
    if (answer.status === 409) this.refreshVisible()
  },

  // Flips a checkbox (the active cell's).
  toggle() {
    const row = this.rowAt(this.active.r)
    const field = this.activeField()
    if (!this.editable || !row || !field) return
    const value = Boolean(row.values[field.key])
    this.saveCell(row.id, field.key, !value, { start: value, shown: !value })
  },

  // Sets one cached value and redraws its row.
  applyValue(rowId, key, value, { flash = false } = {}) {
    const row = this.source.find(rowId)
    if (!row) return
    row.values = { ...row.values, [key]: value }
    const primary = this.fields.find(field => field.primary)
    if (primary?.key === key) row.title = value || ""
    this.redrawRow(rowId, flash ? [ key ] : [])
  },

  // A row as the server sent it, in place of the cached one.
  applyRow(row) {
    this.source.replace(row)
    this.redrawRow(row.id)
  },

  redrawRow(rowId, flashKeys = []) {
    const line = this.lineOfRow(rowId)
    const el = line === null ? null : this.rendered.get(line)
    if (!el) return
    const hadFocus = el.contains(document.activeElement)
    this.fill(el, line)
    this.paintSelection()
    if (hadFocus) this.focus()
    flashKeys.forEach(key => {
      const c = this.columns.list.findIndex(column => column.field.key === key)
      const cell = el.querySelector(`[data-c="${c}"]`)
      cell?.classList.add("grid-cell--flash")
      setTimeout(() => cell?.classList.remove("grid-cell--flash"), 1200)
    })
  },

  // The server's sentence beside a cell, with an action when there is one.
  showProblem(rowId, key, text, action = null) {
    this.closeProblem()
    const line = this.lineOfRow(rowId)
    const c = this.columns.list.findIndex(column => column.field.key === key)
    if (line === null || c < 0) return this.say(text)
    const column = this.columns.list[c]
    const note = document.createElement("div")
    note.className = "grid-problem"
    note.setAttribute("role", "alert")
    note.style.top = `${(line + 1) * ROW_HEIGHT}px`
    note.style.left = `${c < this.columns.frozen ? this.viewport.scrollLeft + column.left : column.left}px`
    const words = document.createElement("span")
    words.textContent = text
    note.append(words)
    if (action) {
      const button = document.createElement("button")
      button.type = "button"
      button.className = "button"
      button.textContent = action.label
      button.addEventListener("click", () => {
        this.closeProblem()
        action.action()
        this.focus()
      })
      note.append(button)
    }
    this.layer.append(note)
    this.problemNote = note
  },

  // True when there was a problem to close.
  closeProblem() {
    if (!this.problemNote) return false
    this.problemNote.remove()
    this.problemNote = null
    return true
  },

  // Adding a choice from the select editor: the field's choices with this
  // name added, through the field endpoint. Answers the new choice or null.
  async addChoice(field, name) {
    const choices = [ ...(field.options.choices || []), name ]
    const answer = await send("PATCH", `/pages/${this.tableId}/fields/${field.id}`, { field: { choices } })
    if (!answer.ok) {
      this.say(answer.errors.join(" "))
      return null
    }
    const updated = answer.data.field
    this.fields = this.fields.map(f => (f.key === updated.key ? updated : f))
    field.options = updated.options
    this.columns = { ...this.columns, list: this.columns.list.map(column => (column.field.key === updated.key ? { ...column, field: updated } : column)) }
    return updated.options.choices.find(choice => choice.name.toLowerCase() === name.toLowerCase()) || null
  },

  // The attachment panel: keep these files, add those. Answers { ok, value, error }.
  async saveFiles(field, keep, added) {
    const rowId = this.editing?.rowId
    if (!rowId) return { ok: false, error: "This row is no longer here." }
    const form = new FormData()
    const name = `values[${field.key}][]`
    if (keep.length === 0 && added.length === 0) form.append(name, "")
    keep.forEach(id => form.append(name, id))
    added.forEach(file => form.append(name, file))
    const answer = await send("PATCH", `/pages/${rowId}/values`, form)
    if (!answer.ok) return { ok: false, error: answer.errors.join(" ") }
    this.applyRow(answer.data.row)
    return { ok: true, value: answer.data.row.values[field.key] }
  },

  // Delete: every editable cell in the selection made blank, in one request.
  async clearSelection() {
    if (!this.editable) return
    const range = this.range()
    const columns = this.columns.list.slice(range.left, range.right + 1).filter(column => !column.field.system && cellFor(column.field).editor)
    if (columns.length === 0) return
    const rows = []
    for (let line = Math.max(0, range.top); line <= range.bottom; line++) {
      const row = this.rowAt(line)
      if (row) rows.push({ id: row.id, values: Object.fromEntries(columns.map(column => [ column.field.key, null ])) })
    }
    if (rows.length === 0) return
    rows.forEach(({ id, values }) => Object.keys(values).forEach(key => this.applyValue(id, key, null)))
    await this.sendCells({ rows }, "Cleared")
  }
}
