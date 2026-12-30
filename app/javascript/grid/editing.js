import { cellFor } from "grid/cells"
import { editorFor } from "grid/editors"
import { send } from "grid/api"

// Editing cells, mixed into Grid. A save shows at once, is written through
// the row's values endpoint with the value the member started from
// (expected), and goes back, with the server's sentence beside the cell,
// when it is refused. While a cell is being edited, a change to it from
// someone else is held, not drawn under the cursor; it is offered when the
// member finishes.
//
// An open editor owns what it needs to save (the row's id, the field, the
// value it started from): the row cache may be dropped or read again under
// it (a new sort, a row trashed, a refresh) and the edit still goes to the
// server. Afterwards the active cell follows the row it edited.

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

  // How a typed character starts editing the active cell: "initial" (the
  // editor opens holding it), "native" (the editor opens and the browser
  // types the key into it: the date input, which takes no text from us), or
  // null (it cannot be edited by typing).
  typing() {
    if (!this.editable || this.active.r < 0) return null
    const row = this.rowAt(this.active.r)
    const field = this.activeField()
    if (!row || !field || field.system) return null
    const editor = cellFor(field).editor
    if (!editor || editor === "toggle") return null
    return editor === "date" ? "native" : "initial"
  },

  // Whether the cell at line and c opens a text-taking editor when text
  // arrives in it.
  typeableAt(line, c) {
    if (!this.editable || line < 0) return false
    const row = this.rowAt(line)
    const field = this.columns.list[c]?.field
    if (!row || !field || field.system) return false
    return [ "text", "number", "long_text", "choice", "choices", "person" ].includes(cellFor(field).editor)
  },

  // Text that arrives in the active cell without a key that opened an editor:
  // an input method's composed text, or text inserted by the browser or an
  // assistive tool. It opens the editor holding that text; nothing else may
  // change the cell (it is editable only so that text can arrive).
  textIn(event) {
    if (this.editor || !event.target.closest?.(".grid-body [data-c]")) return
    // Text that reached the cell anyway (an input method's composition, or
    // an insertion that sent no beforeinput) is taken out of it again and
    // handed to the editor.
    if (event.type === "compositionend" || (event.type === "input" && !event.isComposing)) {
      const row = this.rowAt(this.active.r)
      if (row) this.redrawRow(row.id)
      if (event.data) this.startEdit(event.data)
      return
    }
    if (event.type === "beforeinput") {
      if (event.isComposing || event.inputType.startsWith("insertComposition")) return
      event.preventDefault()
      if ((event.inputType === "insertText" || event.inputType === "insertReplacementText") && event.data) this.startEdit(event.data)
      return
    }
    event.preventDefault() // cut, drop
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
      if (!this.explainError()) this.showProblem(row.id, field.key, `${field.name} is ${field.computed ? "worked out" : "set"} by datum and cannot be changed.`)
      return false
    }
    if (type.editor === "toggle") {
      if (initial === undefined) this.toggle()
      return initial === undefined
    }

    const cell = this.activeCell()
    const column = this.columns.list[this.active.c]
    const Editor = editorFor(type.editor)
    const left = this.editorLeft(this.active.c)
    const line = this.active.r
    this.editing = {
      rowId: row.id, key: field.key, field, start: row.values[field.key], after: this.savingAt(row.id, field.key), row, line, c: this.active.c,
      below: this.rowAt(line + 1)?.id ?? null
    }
    try {
      this.editor = new Editor({
        layer: this.layer,
        box: { top: line * this.rowHeight, left, width: column.width, height: this.rowHeight },
        field, value: row.values[field.key], after: this.editing.after, initial, ctx: this.ctx,
        onDone: result => this.finishEdit(result)
      })
      cell?.classList.add("grid-cell--editing")
      this.editor.focus()
    } catch (error) {
      // An editor that cannot open must not leave a half-open state behind.
      this.editor?.destroy()
      this.editor = null
      this.editing = null
      this.say(`${field.name} could not be edited here. Open the row to change it.`)
      console.error(error)
    }
    return true
  },

  finishEdit(result) {
    const editing = this.editing
    const { rowId, key, start, held, after } = editing
    const { touched } = this.editor
    this.editor.destroy()
    this.editor = null
    this.editing = null
    const differs = value => JSON.stringify(stored(result.value)) !== JSON.stringify(stored(value))
    // Typed as it is shown is a change too, while another value is being saved.
    if (result.commit && (differs(start) || (after && touched && differs(after.shown)))) {
      const save = this.saveCell(rowId, key, result.raw, { start, shown: result.value, held, after })
      this.pendingSave = save
      save.then(() => { if (this.pendingSave === save) this.pendingSave = null })
    } else if (held !== undefined) {
      this.applyValue(rowId, key, held.value, { flash: true })
    } else {
      this.redrawRow(rowId)
    }
    this.followEdit(editing, result.move)
  },

  // The active cell after an edit: the row it edited, wherever that row is
  // now. Enter moves down only while the next line is still the row that
  // was below it; when the row cannot be found, the active cell stays put.
  followEdit({ rowId, line: startLine, c, below }, move) {
    const found = this.lineOfRow(rowId)
    let line = found ?? startLine
    let col = c
    if (move === "down" && found !== null && below !== null && this.rowAt(found + 1)?.id === below) line = found + 1
    if (move === "right") col = c + 1
    if (move === "left") col = c - 1
    this.moveTo(line, col)
  },

  // Writes one cell, whether or not its row is still in the cache. start:
  // the value the member began from (sent as expected, so a change someone
  // else made first answers 409); shown: what the cell shows until the
  // server answers; after: the change to this cell that was on its way when
  // the edit began (grid/saving), which it follows and starts from.
  async saveCell(rowId, key, raw, { start, shown, held, after, expected = true }) {
    let before = this.source.find(rowId)?.values[key] ?? start
    this.refused.delete(`${rowId}:${key}`)
    const saved = this.noteSaving(rowId, key, shown, { start, after })
    const answer = await this.history.write("PATCH", `/pages/${rowId}/values`, async () => {
      if (after) start = before = await after.from(start)
      return { values: { [key]: raw }, ...(expected && { expected: { [key]: stored(start) } }) }
    })
    if (answer.ok) {
      // Nothing to change: the answer may hold what someone else wrote.
      const now = answer.data.row.values[key] ?? null
      saved(key in answer.data.changed || JSON.stringify(stored(now)) === JSON.stringify(stored(shown)) ? now : start ?? null)
      this.applyRow(answer.data.row)
      this.soonSummaries()
      return true
    }

    saved()
    if (!this.savingAt(rowId, key)) this.applyValue(rowId, key, held ? held.value : before)
    if (answer.status === 404) {
      // What was typed; a choice or a person by name, not by id.
      const field = this.fields.find(f => f.key === key)
      const listed = field && [ "choice", "choices", "person" ].includes(cellFor(field).editor)
      const text = listed ? cellFor(field).text(shown, field, this.ctx, null) : String(raw ?? "")
      this.giveBack("Not saved: this row was moved to the trash, or you can no longer change it.", text)
      return false
    }
    const keepMine = answer.status === 409
      ? { label: "Keep mine", action: () => this.saveCell(rowId, key, raw, { start, shown, expected: false }) }
      : null
    this.showProblem(rowId, key, answer.errors.join(" "), keepMine)
    if (answer.status === 409) this.refreshVisible()
    return false
  },

  // Before the grid gives way to the list (M14: a tablet turned): an open
  // edit is saved, and the save waited for. False when it was not saved:
  // the editor or the cell says why, and the grid stays.
  async settle() {
    if (this.editor && !this.editor.commit(null)) return false
    return this.pendingSave ? this.pendingSave : true
  },

  // Closes the open editor without saving, giving its text back.
  dropEditor(reason) {
    if (!this.editor) return
    const text = this.editor.typed()
    this.editor.destroy()
    this.editor = null
    this.editing = null
    this.giveBack(`Not saved: ${reason}.`, text)
  },

  // Where an editor box starts over column c (a frozen column stays put).
  editorLeft(c) {
    const column = this.columns.list[c]
    return c < this.columns.frozen ? this.viewport.scrollLeft + column.left : column.left
  },

  // After the columns change: the open editor moves with its field, or,
  // when its field is gone from the view, closes and gives its text back.
  keepEditorOnItsField() {
    if (!this.editor) return
    const { key, field } = this.editing
    const c = this.columns.list.findIndex(column => column.field.key === key)
    if (c < 0) {
      const still = this.fields.some(other => other.key === key)
      return this.dropEditor(still ? `the field ${field.name} is no longer shown in this view` : `the field ${field.name} was deleted`)
    }
    this.editing.c = c
    this.editor.place(this.editorLeft(c), this.columns.list[c].width)
  },

  // Flips a checkbox (the active cell's).
  toggle() {
    const row = this.rowAt(this.active.r)
    const field = this.activeField()
    if (!this.editable || !row || !field) return
    const value = Boolean(row.values[field.key])
    this.saveCell(row.id, field.key, !value, { start: value, shown: !value, after: this.savingAt(row.id, field.key) })
  },

  // Sets one cached value and redraws its row.
  applyValue(rowId, key, value, { flash = false } = {}) {
    if (this.setValue(rowId, key, value)) this.redrawRow(rowId, flash ? [ key ] : [])
  },

  // The same without drawing it. False when the row is not here.
  setValue(rowId, key, value) {
    const row = this.source.find(rowId)
    if (!row) return false
    row.values = { ...row.values, [key]: value }
    const primary = this.fields.find(field => field.primary)
    if (primary?.key === key) row.title = value || ""
    return true
  },

  // A row as the server sent it, in place of the cached one.
  applyRow(row) {
    this.source.replace(row)
    this.keepUnsaved()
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

  // A value worked out to an error says its sentence beside the cell: the
  // tooltip's equivalent for a keyboard and a touch screen (M14). True when
  // the active cell holds an error.
  explainError() {
    const row = this.rowAt(this.active.r), field = this.activeField()
    const value = row && field && row.values[field.key]
    if (!value || typeof value !== "object" || Array.isArray(value) || !("error" in value)) return false
    this.showProblem(row.id, field.key, `${field.name}: ${value.error}`)
    return true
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
    note.style.top = `${(line + 1) * this.rowHeight}px`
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
    this.problemAt = `${rowId}:${key}`
  },

  // A later change to the cell was saved: what was said about it before is over.
  forgetProblem(rowId, key) {
    this.refused.delete(`${rowId}:${key}`)
    if (!this.problemNote || this.problemAt !== `${rowId}:${key}`) return
    const focused = this.problemNote.contains(document.activeElement)
    this.closeProblem()
    if (focused) this.focus()
  },

  // True when there was a problem to close.
  closeProblem() {
    if (!this.problemNote) return false
    this.problemNote.remove()
    this.problemNote = null
    return true
  },

  // Adding a choice from the select editor: one choice, added on the
  // server to the field as it is there (never a list from here). Answers
  // the choice, new or already there, or null.
  async addChoice(field, name) {
    const answer = await send("POST", `/pages/${this.tableId}/fields/${field.id}/choices`, { name })
    if (!answer.ok) {
      this.say(answer.errors.join(" "))
      return null
    }
    const updated = answer.data.field
    this.fields = this.fields.map(f => (f.key === updated.key ? updated : f))
    field.options = updated.options
    this.columns = { ...this.columns, list: this.columns.list.map(column => (column.field.key === updated.key ? { ...column, field: updated } : column)) }
    return answer.data.choice
  },

  // The link editor: one row added or removed ({ add: [id] } or { remove:
  // [id] }, or a function that says so once it is this write's turn), changed
  // on the server in the list as it is there. Answers { ok, value, error }.
  async saveLinks(field, ops) {
    const rowId = this.editing?.rowId
    if (!rowId) return { ok: false, error: "This row is no longer here." }
    const start = this.source.find(rowId)?.values[field.key] ?? null, after = this.savingAt(rowId, field.key)
    const saved = this.noteSaving(rowId, field.key, undefined, { start, after })
    let seen, sent
    const answer = await this.history.write("PATCH", `/pages/${rowId}/values`, async () => {
      seen = after ? await after.from(start) : start
      sent = typeof ops === "function" ? await ops() : ops
      return { values: { [field.key]: sent } }
    })
    if (!answer.ok) {
      saved()
      return { ok: false, error: answer.errors.join(" ") }
    }
    // Rows someone else linked meanwhile are in the answer, not yet seen.
    const now = answer.data.row.values[field.key] ?? null
    const known = [ ...(seen?.rows || []).map(row => row.id), ...(sent.add || []) ]
    saved(now?.rows ? { ...now, rows: now.rows.filter(row => known.includes(row.id)) } : now)
    this.applyRow(answer.data.row)
    return { ok: true, value: answer.data.row.values[field.key] }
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
    const answer = await this.history.write("PATCH", `/pages/${rowId}/values`, form)
    if (!answer.ok) return { ok: false, error: answer.errors.join(" ") }
    this.applyRow(answer.data.row)
    return { ok: true, value: answer.data.row.values[field.key] }
  }
}
