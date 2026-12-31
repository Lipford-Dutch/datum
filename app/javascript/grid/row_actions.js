import { openMenu, closePopup, element } from "grid/menu"
import { cellFor } from "grid/cells"
import { HeldKeys, AFTER } from "grid/held_keys"
import { typedValue, textOf } from "grid/typed"
import { send } from "grid/api"
import { sentBy } from "sends"
import { BLOCK } from "grid/rows"
import { toast } from "toast"
import { leaveRow } from "row_forms"
import { focusClose, showPlace } from "grid/row_panel"
import { addressOf, VERB } from "web_address"

const ADDING = "Adding a row…"
const LATE = "The new row is taking too long. It shows here when it is added."
const UNREAD = "The row is added, but it could not be shown yet."
const FILTERED = "The row is added. This view's filter does not show it."

// Why the server took nothing: its own sentences, or that it was not reached.
function refusal(start, { status, errors }) {
  return status === 0 ? `${start.replace(":", ".")} Check the connection and try again.` : `${start} ${errors.join(" ")}`
}

// Rows from the grid, mixed into Grid: adding one at the end or below the
// active row, the row menu (open, duplicate, delete), dragging a row to a
// new place when the view has no sort, and the side panel that shows a
// row's page without leaving the grid.
export default {
  // A drag handle before the title, when rows can be reordered here.
  rowControls(row) {
    if (!this.sortable) return []
    const grip = element("span", { className: "grid-grip", "data-grip": row.id, "aria-hidden": "true", title: "Drag to move the row" })
    grip.append(this.icon("grip-vertical"))
    return [ grip ]
  },

  rowMenu(line, point) {
    const row = this.rowAt(line)
    if (!row) return
    const anchor = this.activeCell() || this.viewport
    const items = [
      { label: "Open row", action: () => this.openRow(row.id), keepFocus: true },
      { label: "Open as a page", href: `/pages/${row.id}` }
    ]
    const field = this.columns.list[this.active.c]?.field
    const address = field && addressOf(field.type, row.values[field.key])
    if (address) items.unshift({ label: `${VERB[field.type]} ${row.values[field.key]}`, href: address, newTab: field.type === "url" }, "-")
    if (this.editable) {
      const selectedCount = this.selectedRows().length
      items.push(
        "-",
        { label: "Insert a row below", action: () => this.insertBelow(), keepFocus: true },
        { label: "Duplicate row", action: () => this.duplicateRow(row), keepFocus: true }
      )
      if (selectedCount > 1) {
        const label = `${selectedCount.toLocaleString()} rows`
        items.push(
          "-",
          { label: `Edit ${label}…`, action: () => this.openBulkEdit(anchor), keepFocus: true },
          { label: `Move ${label} to trash`, danger: true, action: () => this.bulkTrashRows() }
        )
      } else {
        items.push({ label: "Delete row", danger: true, action: () => this.deleteRow(row) })
      }
    }
    openMenu({ anchor, point, label: `Row ${row.title || "Untitled"}`, items, returnTo: anchor })
  },

  // Adds a row (values: { key => value }) just before the row before (nil:
  // last), and moves to it: to field, its editor open when edit. What is
  // typed from now until the row is there is held (held_keys.js) and goes to
  // it then; Shift+Enter meanwhile adds one more below. When there is no row
  // to show, or it takes too long, the member has their text back.
  async addAndShow({ values = {}, before = null, field, edit = false, button = null }) {
    if (this.adding && !this.adding.left) return
    closePopup()
    const held = this.adding = new HeldKeys(this, { field, edit, had: values })
    this.addings.add(held)
    this.say(ADDING)
    while (held.rows.length) {
      const adding = this.addRowWith(values, before, button)
      button = null // The rows typed after this one are not its.
      const added = await Promise.race([ adding, held.late ])
      await held.word()
      if (added.id && !added.sentence && held.rows.length === 1) await held.date()
      if (this.closed) break
      if (added === "late") {
        this.endAdding(held, LATE)
        const { sentence } = await adding
        if (this.closed) break
        if (sentence || this.el.status.textContent === LATE) this.say(sentence || "")
        break
      }
      if (added.sentence) {
        this.endAdding(held, added.sentence)
        break
      }
      values = {}
      if (held.rows.length > 1) {
        this.fillRow(added.id, held.rows.shift().values)
        held.wait()
      } else {
        this.showAdded(held, added)
      }
    }
    this.addings.delete(held)
    if (this.adding === held) this.adding = null
  },

  // The last of the rows is there: what was typed goes to it, and the active
  // cell too, unless the member has moved on. Text still being typed goes on
  // in its editor.
  showAdded(held, { id, line }) {
    const { left } = held
    const text = held.box.value
    const { untouched } = held
    line = this.lineOfRow(id) ?? line
    held.box.value = ""
    held.close()
    const row = held.rows.shift()
    const c = Math.max(0, this.columns.list.findIndex(column => column.field.key === row.field.key))
    this.doneAdding(held)
    const opens = !left && !row.done && (text || row.editing)
    const types = opens && ![ "toggle", "date", undefined ].includes(cellFor(row.field).editor)
    if (text && row.done) held.lost.push({ sentence: AFTER, text })
    else if (text && !types) held.put(row, text)
    if (!left) this.moveTo(line, c)
    this.fillRow(id, row.values)
    if (types) this.startEdit(untouched ? undefined : text)
    else if (opens && !text && cellFor(row.field).editor !== "toggle") this.startEdit()
    else if (!left && row.done) this.goOnFrom(line, c, row.done)
    if (held.lost.length === 0) return
    held.lost.forEach(({ sentence, text }) => this.giveBack(sentence, text))
    if (!left) this.leaveCells()
  },

  // Where Enter, Tab or an arrow went on to from the new row.
  goOnFrom(line, c, { step, to }) {
    const next = line + step
    if (next < 0 || next >= this.display.count) return
    this.moveTo(this.landing(next, step), to === "first" ? 0 : to === "last" ? this.columns.list.length - 1 : c)
  },

  // No row to type in: the text goes back to the member, and the focus to
  // that sentence, so the keys that follow change no other row.
  endAdding(held, sentence) {
    const { left } = held
    const text = held.takeAll()
    held.close()
    if (!this.closed) this.doneAdding(held)
    this.giveBack(held.unfinished ? `${sentence} The last word was not finished, so check it.` : sentence, text)
    if (!left && !this.closed) this.leaveCells()
  },

  // What is typed for the new row, after "Adding a row…", so it is seen.
  showTyped(held) {
    if (this.adding === held && this.el.status.textContent === ADDING) this.el.typed.textContent = held.typed
  },

  // The line "Adding a row…" goes, unless another row is still on its way.
  doneAdding(held) {
    if (this.adding === held && this.el.status.textContent === ADDING) this.say("")
  },

  // Writes what was typed for a new row, as a paste would; a value its field
  // refuses is said and given back.
  async fillRow(id, typed) {
    const values = {}, shown = {}, before = {}
    Object.entries(typed).forEach(([ key, entry ]) => {
      const field = this.fields.find(other => other.key === key)
      if (!field) return this.giveBack("Not saved: the field was deleted.", textOf(entry))
      const now = this.source.find(id)?.values[key]
      const { value, shown: seen, problems = [] } = typedValue(field, entry, now, this.members)
      problems.forEach(({ sentence, text }) => this.giveBack(sentence, text))
      if (value === undefined) return
      values[key] = value
      shown[key] = seen
      before[key] = now ?? null
    })
    const keys = Object.keys(values)
    if (keys.length === 0) return
    const texts = keys => keys.map(key => textOf(typed[key])).filter(Boolean).join("\t")
    const noted = this.noteCells([ { id, values } ], shown)
    const answer = await this.history.write("PATCH", `/pages/${this.tableId}/cells`, { rows: [ { id, values } ], add: [] })
    noted(answer)
    if (!this.closed && !(answer.ok && answer.data.rows.some(row => row.id === id))) {
      keys.forEach(key => this.savingAt(id, key) || this.applyValue(id, key, before[key]))
    }
    if (!answer.ok) return this.giveBack(refusal("Not saved:", answer), texts(keys))
    const { rows, refused } = answer.data
    if (!this.closed) {
      refused.forEach(({ row, field, message }) => field && this.refused.set(`${row}:${field}`, message))
      rows.forEach(row => this.applyRow(row))
      this.soonSummaries()
    }
    if (refused.length) {
      const lost = refused.some(({ field }) => !field) ? keys : refused.map(({ field }) => field)
      this.giveBack(`Not saved: ${[ ...new Set(refused.map(item => item.message)) ].join(" ")}`, texts(lost))
    }
  },

  // Adds the row, puts it in its place (unless the view has a sort) and reads
  // the rows around it. Answers { id, line }, or { sentence } saying why
  // there is no line to show.
  async addRowWith(values, before, button = null) {
    const answer = await sentBy(button, send("POST", `/pages/${this.tableId}/rows`, { values }))
    if (!answer.ok) return { sentence: refusal("Not added:", answer) }
    const id = answer.data.row.id
    if (before && this.sortable) await send("PATCH", `/pages/${id}/move`, { before_id: before })
    if (this.closed) return { id }
    this.source.total += 1
    this.updateDisplay()
    await this.refreshAround(id)
    const line = this.lineOfRow(id)
    if (line !== null) return { id, line }
    return { id, sentence: this.source.failing ? UNREAD : FILTERED }
  },

  // Reads the rows around a row's new place (or the end) and draws them.
  async refreshAround(id) {
    await this.refreshVisible()
    if (this.lineOfRow(id) !== null) return
    const last = Math.max(0, this.source.total - 1)
    const first = Math.max(0, last - (BLOCK - 1))
    await this.source.refresh(first, last)
    // Another change read these rows again meanwhile: wait for that read.
    if (!this.source.failing) await this.source.ensure(first, last)
    if (!this.closed) this.loaded()
  },

  // "Add a row": a new row at the end, its first cell ready to type in.
  async addRow(button) {
    if (this.columns.list.length === 0) { // pressed before the first rows came
      const { sentence } = await this.addRowWith({}, null, button)
      return sentence && this.say(sentence)
    }
    return this.addAndShow({ field: this.columns.list[0].field, edit: true, button })
  },

  // Shift+Enter: a new row just below the active one.
  insertBelow() {
    const below = this.display.item(this.active.r + 1)
    const next = below && below.row !== undefined ? this.source.row(below.row) : null
    return this.addAndShow({ before: next?.id, field: this.activeField() })
  },

  duplicateRow(row) {
    const values = {}
    this.fields.forEach(field => {
      const value = row.values[field.key]
      if (field.system || field.type === "attachment" || value === null || value === undefined || value === false) return
      values[field.key] = typeof value === "number" ? String(value) : value
    })
    const index = this.source.indexOf(row.id)
    const next = index === undefined ? null : this.source.row(index + 1)
    return this.addAndShow({ values, before: next?.id, field: this.activeField() })
  },

  async deleteRow(row) {
    const answer = await send("DELETE", `/pages/${row.id}`)
    if (!answer.ok) return this.say(`Not deleted: ${answer.errors.join(" ")}`)
    const title = row.title || "Untitled"
    this.say(`${title} is in the trash.`)
    toast(`${title} is in the trash.`, { label: "Undo", action: () => this.restoreRow(row.id, title) })
    if (this.el.panel && !this.el.panel.hidden && this.openRowId === row.id) this.closeRow()
    this.source.total = Math.max(0, this.source.total - 1)
    this.updateDisplay()
    await this.refreshVisible()
    this.moveTo(this.active.r, this.active.c)
  },

  // Undoing a delete: the row comes back from the trash, where it was.
  async restoreRow(id, title) {
    const answer = await send("POST", `/trash/pages/${id}/restoration`)
    if (!answer.ok) return toast(`${title} could not be restored: ${answer.errors.join(" ")}`)
    if (!this.viewport?.isConnected) return toast(`${title} is restored.`)
    this.source.total += 1
    this.updateDisplay()
    await this.refreshAround(id)
    this.say(`${title} is restored.`)
    const line = this.lineOfRow(id)
    if (line !== null) this.moveTo(line, this.active.c)
  },

  // Dragging a row by its handle to a new place (only with no sort or grouping).
  dragRow(event) {
    event.preventDefault()
    const id = Number(event.target.closest("[data-grip]").dataset.grip)
    const from = this.lineOfRow(id)
    const marker = element("div", { className: "grid-drop grid-drop--row" })
    marker.style.width = `${this.columns.width}px`
    let target = from
    const move = over => {
      const y = over.clientY - this.viewport.getBoundingClientRect().top - this.headHeight + this.viewport.scrollTop
      target = Math.max(0, Math.min(this.display.count, Math.round(y / this.rowHeight)))
      marker.style.top = `${target * this.rowHeight}px`
      if (!marker.isConnected) this.layer.append(marker)
    }
    const up = async () => {
      document.removeEventListener("pointermove", move)
      document.removeEventListener("pointerup", up)
      marker.remove()
      if (target === from || target === from + 1) return
      const before = target < this.display.count ? this.rowAt(target) : null
      if (target < this.display.count && !before) return
      const answer = await send("PATCH", `/pages/${id}/move`, { before_id: before ? before.id : "" })
      if (!answer.ok) return this.say(`Not moved: ${answer.errors.join(" ")}`)
      await this.refreshVisible()
      const line = this.lineOfRow(id)
      if (line !== null) this.moveTo(line, 0)
    }
    document.addEventListener("pointermove", move)
    document.addEventListener("pointerup", up)
  },

  // The row's page in the side panel; the grid stays as it is. A grid with
  // no panel (embedded in a page) opens the row as its page.
  async openRow(id, { keepFocus = false } = {}) {
    if (this.el.panel && !this.el.panel.hidden && !(await leaveRow(this.el.panelFrame))) return
    const { panel, panelFrame, panelLink, panelTitle } = this.el
    if (!panel) return window.Turbo ? window.Turbo.visit(`/pages/${id}`) : window.location.assign(`/pages/${id}`)
    const row = this.source.find(id)
    this.openRowId = id
    panelTitle.textContent = row?.title || "Untitled"
    panelLink.href = `/pages/${id}`
    panelFrame.src = `/pages/${id}`
    // Each row starts at the top of the panel, also once its page has come.
    panel.scrollTop = 0
    panelFrame.loaded?.then(() => { if (this.openRowId === id) panel.scrollTop = 0 })
    panel.hidden = false
    this.element.classList.add("grid--panel-open")
    this.updatePanelNav()
    if (!keepFocus) this.el.panelClose.focus()
  },

  updatePanelNav() {
    showPlace(this.el, this.source.indexOf(this.openRowId), this.source.total)
  },

  async stepRow(delta) {
    if (!this.el.panel || this.el.panel.hidden || this.steppingRow) return
    const index = this.source.indexOf(this.openRowId)
    if (index === undefined) return
    const target = index + delta
    if (target < 0 || target >= this.source.total) return
    this.steppingRow = true
    try {
      await this.source.ensure(target, target)
      const next = this.source.row(target)
      if (!next) return
      await this.openRow(next.id, { keepFocus: true })
      const line = this.lineOfRow(next.id)
      if (line !== null) {
        this.active = { r: line, c: this.active.c }
        this.anchor = { ...this.active }
        this.reveal()
        this.render()
        this.paintSelection()
      }
      focusClose(this.el)
    } finally {
      this.steppingRow = false
    }
  },

  // Closes the panel once its row's changes are saved.
  async closeRow() {
    if (!this.el.panel || this.el.panel.hidden || !(await leaveRow(this.el.panelFrame))) return
    this.hideRow()
    this.focus()
  },

  hideRow() {
    const { panel, panelFrame } = this.el
    if (!panel || panel.hidden) return
    panel.hidden = true
    panelFrame.removeAttribute("src")
    panelFrame.replaceChildren()
    this.element.classList.remove("grid--panel-open")
  }
}

