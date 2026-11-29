import { RowSource } from "grid/rows"
import { Display, groupKey } from "grid/display"
import { columnsFor, columnWindow } from "grid/columns"
import { cellFor } from "grid/cells"
import { Toolbar } from "grid/toolbar"
import { closePopup } from "grid/menu"
import { listen } from "grid/live"
import { get, send } from "grid/api"
import editing from "grid/editing"
import clipboard from "grid/clipboard"
import header from "grid/header"
import rowActions from "grid/row_actions"
import changes from "grid/changes"

import { ROW_HEIGHT } from "grid/constants"

const BUFFER = 8 // rows drawn above and below the screen

// The grid of one view: only the lines on screen (and BUFFER either side)
// are in the page, filled from a block cache as JSON arrives. It follows the
// ARIA grid pattern: the header is line -1, rows are lines 0 and on, and one
// cell at a time is in the tab order (roving focus). Editing, the clipboard,
// the header, row actions and live changes are in their own modules, mixed
// into this class.
export class Grid {
  constructor(root, options) {
    this.element = root
    Object.assign(this, options) // tableId, view, members, editable, memberId, types, icons, el
    this.fields = [] // from the first block of rows
    this.members = new Map(options.members.map(member => [ member.id, member ]))
    this.ctx = {
      members: this.members,
      editable: this.editable,
      addChoice: (field, name) => this.addChoice(field, name),
      saveFiles: (field, keep, added) => this.saveFiles(field, keep, added),
      rowOf: () => this.editing && this.source.find(this.editing.rowId)
    }
    this.active = { r: 0, c: 0 }
    this.anchor = { r: 0, c: 0 }
    this.rendered = new Map()
    this.collapsed = new Set()
    this.refused = new Map() // "row:key" => sentence, from the last paste or clear

    this.viewport = this.el.viewport
    this.build()
    this.toolbar = new Toolbar(this.el.toolbar, this)
    this.reshape()
    this.source = new RowSource(this.rowsUrl(), {
      onLoad: () => this.loaded(),
      onError: (errors, status) => (status === 404 ? this.lost() : this.say(errors.join(" ")))
    })
    this.source.load(0)
    this.listening = listen(this.tableId, this)
  }

  destroy() {
    closePopup()
    this.listening?.then(subscription => subscription.unsubscribe())
  }

  rowsUrl() {
    return `/pages/${this.tableId}/rows.json?view=${this.view.id}`
  }

  // --- The page structure ---

  build() {
    const vp = this.viewport
    vp.setAttribute("role", "grid")
    vp.setAttribute("aria-multiselectable", "true")
    if (!this.editable) vp.setAttribute("aria-readonly", "true")
    this.head = document.createElement("div")
    this.head.className = "grid-head"
    this.head.setAttribute("role", "rowgroup")
    this.headRow = document.createElement("div")
    this.headRow.className = "grid-row grid-row--head"
    this.headRow.setAttribute("role", "row")
    this.headRow.setAttribute("aria-rowindex", "1")
    this.head.append(this.headRow)
    this.body = document.createElement("div")
    this.body.className = "grid-body"
    this.body.setAttribute("role", "rowgroup")
    this.layer = document.createElement("div")
    this.layer.className = "grid-layer"
    vp.replaceChildren(this.head, this.body, this.layer)

    let queued = false
    vp.addEventListener("scroll", () => {
      if (queued) return
      queued = true
      requestAnimationFrame(() => {
        queued = false
        this.render()
      })
    })
    vp.addEventListener("keydown", event => this.key(event))
    vp.addEventListener("pointerdown", event => this.pointerDown(event))
    vp.addEventListener("dblclick", event => this.doubleClick(event))
    vp.addEventListener("contextmenu", event => this.contextMenu(event))
    vp.addEventListener("copy", event => this.copy(event))
    vp.addEventListener("paste", event => this.paste(event))
    vp.addEventListener("focusin", event => this.focusIn(event))
    new ResizeObserver(() => this.render()).observe(vp)
  }

  // Fields or view settings changed: lay the columns out again.
  reshape() {
    this.columns = columnsFor(this.fields, this.view)
    this.window = columnWindow(this.columns, this.viewport.scrollLeft, this.viewport.clientWidth)
    this.sortable = this.editable && this.view.sorts.length === 0 && !this.view.group_by
    this.clampActive()
    this.toolbar.render()
    this.renderHead()
    this.repaint()
  }

  get headHeight() {
    return this.head.offsetHeight || ROW_HEIGHT
  }

  // --- Rows and lines ---

  loaded() {
    if (this.fields.length === 0 && this.source.fields) {
      this.fields = this.source.fields
      this.reshape()
    }
    this.updateDisplay()
    this.repaint()
  }

  updateDisplay() {
    this.display = new Display(this.source.total, this.source.groups, this.collapsed)
    this.viewport.setAttribute("aria-rowcount", String(this.display.count + 1))
    this.body.style.height = `${this.display.count * ROW_HEIGHT}px`
    this.clampActive()
    this.updateCount()
  }

  // The row on a line, or null (a heading, or still loading).
  rowAt(line) {
    const item = this.display?.item(line)
    return item && item.row !== undefined ? this.source.row(item.row) : null
  }

  lineOfRow(id) {
    const index = this.source.indexOf(id)
    return index === undefined ? null : this.display.lineOf(index)
  }

  // Reads the rows on screen again, keeping them shown until the answer.
  async refreshVisible() {
    if (this.closed) return
    const first = Math.floor(this.viewport.scrollTop / ROW_HEIGHT)
    const last = first + Math.ceil(this.viewport.clientHeight / ROW_HEIGHT) + BUFFER
    const index = line => this.display?.item(Math.min(line, Math.max(0, this.display.count - 1)))?.row ?? 0
    if (await this.source.refresh(index(Math.max(0, first - BUFFER)), Math.max(index(last), index(first)))) {
      this.hint(false)
      this.loaded()
    }
  }

  // Everything again from the server (the view's filters or order changed).
  reload() {
    if (this.closed) return
    this.source.url = this.rowsUrl()
    this.source.clear()
    this.refused.clear()
    this.hint(false)
    this.viewport.scrollTop = 0
    this.active = { r: Math.min(this.active.r, 0), c: this.active.c }
    this.anchor = { ...this.active }
    this.source.load(0)
    this.repaint()
  }

  // --- Drawing ---

  // Draws every line on screen again. Elements stay where they can (a line
  // keeps its element, a row its cells), so focus and the browser's place
  // are not lost.
  repaint() {
    const focused = this.viewport.contains(document.activeElement) && !this.editor
    for (const [ line, el ] of this.rendered) {
      if (this.display && line < this.display.count) {
        this.fill(el, line)
      } else {
        el.remove()
        this.rendered.delete(line)
      }
    }
    this.render()
    this.paintSelection()
    if (focused && !this.viewport.contains(document.activeElement)) this.focus()
  }

  render() {
    if (!this.display) return
    const count = this.display.count
    const top = this.viewport.scrollTop
    const height = this.viewport.clientHeight
    const first = Math.max(0, Math.floor(top / ROW_HEIGHT) - BUFFER)
    const last = Math.min(count - 1, Math.ceil((top + height) / ROW_HEIGHT) + BUFFER)
    const window = columnWindow(this.columns, this.viewport.scrollLeft, this.viewport.clientWidth)
    if (this.active.c >= window[1] && this.active.c < this.columns.list.length) window[1] = this.active.c + 1
    if (this.active.c >= this.columns.frozen && this.active.c < window[0]) window[0] = this.active.c
    const sideways = String(window) !== String(this.window)
    this.window = window
    if (sideways) this.renderHead()

    const keep = this.active.r >= 0 && this.active.r < count ? this.active.r : -1
    const spare = []
    for (const [line, el] of this.rendered) {
      if ((line < first || line > last) && line !== keep) {
        this.rendered.delete(line)
        spare.push(el)
      }
    }
    const lines = []
    for (let line = first; line <= last; line++) lines.push(line)
    if (keep >= 0 && (keep < first || keep > last)) lines.push(keep)
    for (const line of lines) {
      let el = this.rendered.get(line)
      if (el && !sideways && el.dataset.filled === "true") continue
      if (!el) {
        el = spare.pop() || this.newRow()
        this.rendered.set(line, el)
      }
      this.fill(el, line)
      this.paintLine(line, el)
      if (!el.parentNode) this.body.append(el)
    }
    spare.forEach(el => el.remove())
  }

  newRow() {
    const el = document.createElement("div")
    el.className = "grid-row"
    el.setAttribute("role", "row")
    return el
  }

  // Fills a line's element: a group heading, a row, or a placeholder. A row
  // laid out as before keeps its cell elements (so the focused cell stays
  // focused) and only their contents are drawn again.
  fill(el, line) {
    el.dataset.line = line
    el.setAttribute("aria-rowindex", String(line + 2))
    el.style.transform = `translateY(${line * ROW_HEIGHT}px)`
    el.style.width = `${this.columns.width}px`
    el.removeAttribute("aria-expanded")
    const item = this.display.item(line)
    if (item.group) {
      el.dataset.layout = ""
      el.replaceChildren()
      return this.fillGroup(el, item)
    }

    const row = this.source.row(item.row)
    el.className = row ? "grid-row" : "grid-row grid-row--loading"
    el.dataset.row = row ? row.id : ""
    el.dataset.filled = String(Boolean(row))
    const { list, frozen } = this.columns
    const [ from, to ] = this.window
    const indexes = []
    for (let c = 0; c < frozen; c++) indexes.push(c)
    for (let c = from; c < to; c++) indexes.push(c)
    const layout = `${list.map(column => `${column.field.key}:${column.width}`).join()}|${frozen}|${from}|${to}`
    if (el.dataset.layout === layout) {
      const cells = [ ...el.children ].filter(child => child.dataset.c)
      indexes.forEach((c, k) => this.cell(row, c, cells[k]))
      return
    }
    el.dataset.layout = layout
    el.replaceChildren(...indexes.slice(0, frozen).map(c => this.cell(row, c)))
    if (from > frozen) el.append(this.spacer(list[from].left - this.columns.frozenWidth))
    el.append(...indexes.slice(frozen).map(c => this.cell(row, c)))
  }

  spacer(width) {
    const spacer = document.createElement("div")
    spacer.className = "grid-spacer"
    spacer.style.width = `${width}px`
    return spacer
  }

  // Draws one cell, into a new element or into the one it had (reuse).
  cell(row, c, reuse) {
    const column = this.columns.list[c]
    const field = column.field
    const type = cellFor(field)
    const cell = reuse || document.createElement("div")
    cell.replaceChildren()
    cell.className = `grid-cell grid-cell--${type.align}`
    cell.setAttribute("role", "gridcell")
    cell.setAttribute("aria-colindex", String(c + 1))
    cell.dataset.c = c
    if (!reuse) cell.tabIndex = -1
    cell.style.width = `${column.width}px`
    cell.removeAttribute("title")
    if (c < this.columns.frozen) {
      cell.classList.add("grid-cell--frozen")
      cell.style.left = `${column.left}px`
    }
    if (c === this.columns.frozen - 1) cell.classList.add("grid-cell--frozen-last")
    cell.toggleAttribute("aria-readonly", Boolean(field.system || !type.editor))
    if (cell.hasAttribute("aria-readonly")) cell.setAttribute("aria-readonly", "true")
    if (!row) return cell

    const value = document.createElement("span")
    value.className = "grid-cell__value"
    type.draw(value, row.values[field.key], field, this.ctx, row)
    if (field.primary) {
      value.classList.add("grid-cell__title")
      cell.append(...this.rowControls(row), value, this.openButton(row))
    } else {
      cell.append(value)
    }
    const refused = this.refused.get(`${row.id}:${field.key}`)
    if (refused) {
      cell.classList.add("grid-cell--refused")
      cell.title = refused
    }
    return cell
  }

  openButton(row) {
    const button = document.createElement("button")
    button.type = "button"
    button.className = "grid-open"
    button.tabIndex = -1
    button.dataset.open = row.id
    button.setAttribute("aria-label", `Open ${row.title || "Untitled"}`)
    button.title = "Open the row (Ctrl+Enter)"
    button.append(this.icon("maximize-2"))
    return button
  }

  fillGroup(el, item) {
    const { group } = item
    const open = !this.collapsed.has(groupKey(group))
    el.className = "grid-row grid-row--group"
    el.dataset.row = ""
    el.dataset.filled = "true"
    el.setAttribute("aria-expanded", String(open))
    const cell = document.createElement("div")
    cell.className = "grid-cell grid-cell--group"
    cell.setAttribute("role", "gridcell")
    cell.setAttribute("aria-colindex", "1")
    cell.setAttribute("aria-colspan", String(this.columns.list.length))
    cell.dataset.c = 0
    cell.dataset.group = item.g
    cell.tabIndex = -1
    const chevron = this.icon("chevron-down")
    chevron.classList.add("grid-group__chevron")
    const name = document.createElement("span")
    name.className = "grid-group__name"
    if (group.more) {
      name.textContent = "More groups"
    } else {
      const field = this.fields.find(f => f.key === this.view.group_by?.field)
      const type = field && cellFor(field)
      if (field && group.value !== null && !(Array.isArray(group.value) && !group.value.length) && group.value !== false) type.draw(name, group.value, field, this.ctx, null)
      else name.textContent = "Empty"
    }
    const count = document.createElement("span")
    count.className = "muted label"
    count.textContent = group.count === 1 ? "1 row" : `${group.count.toLocaleString()} rows`
    cell.append(chevron, name, count)
    el.append(cell)
  }

  icon(name) {
    const template = this.icons[name]
    const svg = template ? template.content.firstElementChild.cloneNode(true) : document.createElement("span")
    svg.classList.add("icon")
    return svg
  }

  // --- The active cell and the selection ---

  clampActive() {
    if (!this.display) return
    const lines = this.display.count
    const cols = this.columns.list.length
    const clamp = position => {
      const r = Math.max(-1, Math.min(position.r, lines - 1))
      const top = r === -1 ? cols + (this.editable ? 1 : 0) : cols
      return { r, c: Math.max(0, Math.min(position.c, top - 1)) }
    }
    this.active = clamp(this.active)
    this.anchor = clamp(this.anchor)
  }

  // The selected rectangle: { top, bottom, left, right } (lines and columns).
  range() {
    const { active: a, anchor: b } = this
    return { top: Math.min(a.r, b.r), bottom: Math.max(a.r, b.r), left: Math.min(a.c, b.c), right: Math.max(a.c, b.c) }
  }

  selected(line, c) {
    const range = this.range()
    return line >= range.top && line <= range.bottom && c >= range.left && c <= range.right && line >= 0
  }

  // Marks the active cell and the selection, and keeps one cell in the tab order.
  paintSelection() {
    const focusInside = this.viewport.contains(document.activeElement) && !this.editor
    let target = null
    for (const [ line, el ] of this.rendered) target = this.paintLine(line, el) || target
    for (const cell of this.headRow.children) {
      if (!cell.dataset.c) continue
      const active = this.active.r === -1 && Number(cell.dataset.c) === this.active.c
      cell.tabIndex = active ? 0 : -1
      cell.classList.toggle("grid-head__cell--active", active)
      if (active) target = cell
    }
    if (!target && this.display?.count === 0) target = this.headRow.querySelector("[data-c]")
    if (target) target.tabIndex = 0
    if (target && focusInside && document.activeElement !== target) target.focus({ preventScroll: true })
    this.updateCount()
  }

  // One line's part of the selection; answers its active cell, if it has it.
  paintLine(line, el) {
    const range = this.range()
    const single = range.top === range.bottom && range.left === range.right
    const inRows = !single && line >= range.top && line <= range.bottom
    let target = null
    for (const cell of el.children) {
      if (!cell.dataset.c) continue
      const c = Number(cell.dataset.c)
      const active = line === this.active.r && (c === this.active.c || Boolean(cell.dataset.group))
      const chosen = inRows && c >= range.left && c <= range.right
      cell.classList.toggle("grid-cell--active", active)
      cell.classList.toggle("grid-cell--selected", chosen)
      cell.setAttribute("aria-selected", String(active || chosen))
      cell.tabIndex = active ? 0 : -1
      if (active) target = cell
    }
    return target
  }

  activeCell() {
    if (this.active.r === -1) return this.headRow.querySelector(`[data-c="${this.active.c}"]`)
    return this.rendered.get(this.active.r)?.querySelector(`[data-c="${this.active.c}"], [data-group]`) || null
  }

  // Moves the active cell (extend: keep the anchor, growing the selection).
  moveTo(r, c, { extend = false } = {}) {
    this.closeProblem()
    this.active = { r, c }
    this.clampActive()
    if (!extend || this.active.r === -1) this.anchor = { ...this.active }
    this.reveal()
    this.render()
    this.paintSelection()
    this.activeCell()?.focus({ preventScroll: true })
  }

  // Scrolls so the active cell is on screen.
  reveal() {
    const vp = this.viewport
    const { r, c } = this.active
    if (r >= 0) {
      const y = r * ROW_HEIGHT
      const room = vp.clientHeight - this.headHeight
      if (y < vp.scrollTop) vp.scrollTop = y
      else if (y + ROW_HEIGHT > vp.scrollTop + room) vp.scrollTop = y + ROW_HEIGHT - room
    }
    const column = this.columns.list[c]
    if (column && c >= this.columns.frozen) {
      const from = vp.scrollLeft + this.columns.frozenWidth
      if (column.left < from) vp.scrollLeft = column.left - this.columns.frozenWidth
      else if (column.left + column.width > vp.scrollLeft + vp.clientWidth) vp.scrollLeft = column.left + column.width - vp.clientWidth
    }
  }

  focus() {
    this.activeCell()?.focus({ preventScroll: true })
  }

  focusIn(event) {
    const cell = event.target.closest?.("[data-c]")
    if (!cell || this.editor) return
    const line = cell.closest(".grid-row--head") ? -1 : Number(cell.closest("[data-line]")?.dataset.line)
    if (Number.isNaN(line)) return
    const c = Number(cell.dataset.c)
    if (line !== this.active.r || c !== this.active.c) {
      this.active = { r: line, c }
      this.anchor = { ...this.active }
      this.paintSelection()
    }
  }

  // --- Keys ---

  get page() {
    return Math.max(1, Math.floor((this.viewport.clientHeight - this.headHeight) / ROW_HEIGHT) - 1)
  }

  key(event) {
    if (!this.display || this.editor || event.defaultPrevented) return
    const { r, c } = this.active
    const lastLine = this.display.count - 1
    const lastCol = this.columns.list.length - 1
    const mod = event.ctrlKey || event.metaKey
    const extend = event.shiftKey
    const go = (line, col) => {
      event.preventDefault()
      this.moveTo(line, col, { extend })
    }

    switch (event.key) {
      case "ArrowDown": return go(r + 1, c)
      case "ArrowUp": return go(r - 1, c)
      case "ArrowRight": return go(r, c + 1)
      case "ArrowLeft": return go(r, c - 1)
      case "PageDown": return go(Math.min(lastLine, r + this.page), c)
      case "PageUp": return go(Math.max(r === -1 ? -1 : 0, r - this.page), c)
      case "Home": return mod ? go(0, 0) : go(r, 0)
      case "End": return mod ? go(lastLine, lastCol) : go(r, lastCol)
      case "Tab": return this.tab(event)
      case "Escape":
        if (this.closeProblem() || this.anchor.r !== r || this.anchor.c !== c) {
          event.preventDefault()
          this.moveTo(r, c)
        }
        return
    }
    if (r === -1) return this.headerKey(event)
    if (this.display.item(r).group) {
      if (event.key === "Enter" || event.key === " ") {
        event.preventDefault()
        this.toggleGroup(this.display.item(r).group)
      }
      return
    }
    if (mod && event.key === "Enter") {
      event.preventDefault()
      const row = this.rowAt(r)
      if (row) this.openRow(row.id)
    } else if (event.key === "Enter" && extend) {
      event.preventDefault()
      if (this.editable) this.insertBelow()
    } else if (event.key === "Enter" || event.key === "F2") {
      event.preventDefault()
      this.startEdit()
    } else if (event.key === " " && this.isToggle()) {
      event.preventDefault()
      this.toggle()
    } else if (event.key === "Delete" || event.key === "Backspace") {
      event.preventDefault()
      this.clearSelection()
    } else if (event.key === "ContextMenu" || (event.key === "F10" && extend)) {
      event.preventDefault()
      this.rowMenu(r)
    } else if (event.key.length === 1 && !mod && !event.altKey) {
      if (this.startEdit(event.key)) event.preventDefault()
    }
  }

  // Tab moves right and wraps to the next row; at either end it leaves the grid.
  tab(event) {
    const { r, c } = this.active
    const lastCol = this.columns.list.length - 1
    const back = event.shiftKey
    let line = r, col = c + (back ? -1 : 1)
    if (col > lastCol) { line = r + 1; col = 0 }
    if (col < 0) { line = r - 1; col = lastCol }
    if (r === -1 || line < 0 || line >= this.display.count) return
    event.preventDefault()
    this.moveTo(line, col)
  }

  // --- The pointer ---

  pointerDown(event) {
    if (event.button !== 0 || this.editor?.element.contains(event.target)) return
    const open = event.target.closest("[data-open]")
    if (open) {
      event.preventDefault()
      return this.openRow(Number(open.dataset.open))
    }
    if (event.target.closest("[data-grip]")) return this.dragRow(event)
    if (event.target.closest(".grid-row--head")) return this.headerPointer(event)
    const cell = event.target.closest("[data-c]")
    const line = Number(cell?.closest("[data-line]")?.dataset.line)
    if (!cell || Number.isNaN(line)) return

    if (this.editor) this.editor.leave()
    event.preventDefault()
    if (cell.dataset.group) {
      this.moveTo(line, 0)
      return this.toggleGroup(this.display.item(line).group)
    }
    const c = Number(cell.dataset.c)
    const wasActive = this.active.r === line && this.active.c === c
    this.moveTo(line, c, { extend: event.shiftKey })
    if (wasActive && this.isToggle() && event.target.closest(".grid-check")) this.toggle()

    // Dragging over cells selects a range.
    const move = over => {
      const target = document.elementFromPoint(over.clientX, over.clientY)?.closest?.("[data-c]")
      const overLine = Number(target?.closest("[data-line]")?.dataset.line)
      if (!target || Number.isNaN(overLine) || target.dataset.group) return
      if (overLine !== this.active.r || Number(target.dataset.c) !== this.active.c) this.moveTo(overLine, Number(target.dataset.c), { extend: true })
    }
    const up = () => {
      document.removeEventListener("pointermove", move)
      document.removeEventListener("pointerup", up)
    }
    document.addEventListener("pointermove", move)
    document.addEventListener("pointerup", up)
  }

  doubleClick(event) {
    const cell = event.target.closest("[data-c]")
    if (cell && cell.closest("[data-line]") && !cell.dataset.group && !this.isToggle()) this.startEdit()
  }

  contextMenu(event) {
    const line = Number(event.target.closest("[data-line]")?.dataset.line)
    if (event.target.closest(".grid-row--head")) {
      event.preventDefault()
      const cell = event.target.closest("[data-c]")
      if (cell) this.headerMenu(Number(cell.dataset.c), { x: event.clientX, y: event.clientY })
    } else if (!Number.isNaN(line) && !this.display.item(line).group) {
      event.preventDefault()
      const cell = event.target.closest("[data-c]")
      if (!this.selected(line, Number(cell?.dataset.c))) this.moveTo(line, Number(cell?.dataset.c || 0))
      this.rowMenu(line, { x: event.clientX, y: event.clientY })
    }
  }

  // --- Groups ---

  toggleGroup(group) {
    const key = groupKey(group)
    this.collapsed.has(key) ? this.collapsed.delete(key) : this.collapsed.add(key)
    const line = this.active.r
    this.updateDisplay()
    this.active.r = Math.min(line, this.display.count - 1)
    this.repaint()
  }

  // --- The view ---

  // Saves view settings (optimistically); the rows reload when their
  // filters, order or grouping changed. Answers { ok, errors }.
  async saveView(patch) {
    const before = this.view
    this.view = { ...this.view, ...patch }
    this.reshape()
    const answer = await send("PATCH", `/pages/${this.tableId}/views/${this.view.id}`, { view: patch })
    if (!answer.ok) {
      this.view = before
      this.reshape()
      this.say(`The view is not saved: ${answer.errors.join(" ")}`)
      return answer
    }
    this.view = answer.data.view
    const query = [ "filters", "sorts", "group_by" ]
    if (query.some(key => JSON.stringify(before[key]) !== JSON.stringify(this.view[key]))) this.reload()
    else this.reshape()
    return answer
  }

  // The fields or this view changed elsewhere: read both again.
  async reloadShape() {
    const answer = await get(`/pages/${this.tableId}/views/${this.view.id}.json`)
    if (!answer.ok) return
    const query = [ "filters", "sorts", "group_by" ].map(key => JSON.stringify(answer.data.view[key])).join()
    const changed = query !== [ "filters", "sorts", "group_by" ].map(key => JSON.stringify(this.view[key])).join()
    this.fields = answer.data.fields
    this.view = answer.data.view
    this.reshape()
    changed ? this.reload() : this.refreshVisible()
  }

  // --- The footer ---

  updateCount() {
    if (!this.display || !this.el.count) return
    const total = this.source.total
    let text = total === 1 ? "1 row" : `${total.toLocaleString()} rows`
    const range = this.range()
    const cells = (range.bottom - range.top + 1) * (range.right - range.left + 1)
    if (range.top >= 0 && cells > 1) {
      text += ` · ${cells.toLocaleString()} cells selected`
      const sum = this.selectionSum(range)
      if (sum !== null) text += ` · sum ${sum}`
    }
    if (this.el.count.textContent !== text) this.el.count.textContent = text
  }

  // The sum of the selected numbers, when every selected field is a number
  // and every row is loaded; exact to the most decimal places among them.
  selectionSum(range) {
    const columns = this.columns.list.slice(range.left, range.right + 1)
    if (!columns.every(column => cellFor(column.field).numeric)) return null
    let places = Math.max(0, ...columns.map(column => column.field.options?.decimals ?? 0))
    const values = []
    for (let line = range.top; line <= range.bottom; line++) {
      const item = this.display.item(line)
      if (item.group) continue
      const row = this.source.loaded(item.row) ? this.source.row(item.row) : null
      if (!row) return null
      columns.forEach(column => {
        const value = row.values[column.field.key]
        if (typeof value !== "number") return
        places = Math.max(places, (String(value).split(".")[1] || "").length)
        values.push(value)
      })
    }
    if (places > 10) return null
    const scale = 10 ** places
    const total = values.reduce((sum, value) => sum + Math.round(value * scale), 0) / scale
    return total.toLocaleString(undefined, { minimumFractionDigits: places, maximumFractionDigits: places })
  }

  // A quiet line under the grid: "rows have changed".
  hint(show) {
    if (this.el.hint) this.el.hint.hidden = !show
  }

  say(text) {
    if (this.el.status) this.el.status.textContent = text
  }
}

Object.assign(Grid.prototype, editing, clipboard, header, rowActions, changes)
