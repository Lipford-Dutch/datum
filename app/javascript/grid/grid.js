import { RowSource, BLOCK } from "grid/rows"
import { Display } from "grid/display"
import { columnsFor, columnWindow } from "grid/columns"
import { Toolbar } from "grid/toolbar"
import { closePopup } from "grid/menu"
import { listen } from "grid/live"
import { applySettings } from "grid/view_settings"
import { PrivateView } from "grid/private_view"
import { get, send } from "grid/api"
import { GridHistory } from "grid/history"
import fillHandle from "grid/fill_handle"
import editing from "grid/editing"
import clipboard from "grid/clipboard"
import header from "grid/header"
import rowActions from "grid/row_actions"
import changes from "grid/changes"
import render from "grid/render"
import selection from "grid/selection"
import keys from "grid/keys"
import groups from "grid/groups"
import footer from "grid/footer"
import tasks from "grid/tasks"
import bulk from "grid/bulk"
import summary from "grid/summary"

import { ROW_HEIGHT, ROW_HEIGHTS, BUFFER } from "grid/constants"

// The grid of one view. This class wires it together: the page structure,
// the row source, the columns, and saving the view. The rest is in modules
// mixed into it, each for one job: drawing (render), the active cell and
// selection (selection), keys and the pointer (keys), group headings
// (groups), the footer, editing, the clipboard, the header, row actions and
// live changes.
export class Grid {
  constructor(root, options) {
    this.element = root
    Object.assign(this, options) // tableId, view, members, editable, memberId, types, icons, el
    this.history = new GridHistory(this)
    this.privateView = new PrivateView(this.memberId, this.tableId, this.view)
    this.view = this.privateView.effective
    this.fields = [] // from the first block of rows
    this.members = new Map(options.members.map(member => [ member.id, member ]))
    this.ctx = {
      members: this.members,
      editable: this.editable,
      wrapped: false,
      addChoice: (field, name) => this.addChoice(field, name),
      saveFiles: (field, keep, added) => this.saveFiles(field, keep, added),
      saveLinks: (field, ops) => this.saveLinks(field, ops), // M6: the link editor
      tableId: this.tableId,
      rowOf: () => this.editing && (this.source.find(this.editing.rowId) || this.editing.row)
    }
    this.active = { r: 0, c: 0 }
    this.anchor = { r: 0, c: 0 }
    this.rendered = new Map()
    this.collapsed = new Set()
    this.refused = new Map() // "row:key" => sentence, from the last paste or clear
    this.findQuery = ""
    this.findOpen = false

    this.viewport = this.el.viewport
    this.build()
    this.toolbar = new Toolbar(this.el.toolbar, this)
    this.reshape()
    this.source = new RowSource(this.rowsUrl(), {
      onLoad: () => this.loaded(),
      onError: (errors, status) => this.loadError(errors, status),
      onFailed: () => this.loadTrouble()
    })
    this.source.load(0)
    this.listening = listen(this.tableId, this)
    this.findKey = event => {
      if ((event.metaKey || event.ctrlKey) && !event.altKey && !event.shiftKey && event.key.toLowerCase() === "f") {
        if (this.element.classList.contains("grid--embedded") && !this.element.contains(document.activeElement)) return
        event.preventDefault()
        this.openFind()
      }
    }
    document.addEventListener("keydown", this.findKey)
  }

  destroy() {
    clearTimeout(this.summaryTimer)
    clearTimeout(this.findTimer)
    document.removeEventListener("keydown", this.findKey)
    this.cancelFill?.()
    this.history = null
    closePopup()
    this.listening?.then(subscription => subscription.unsubscribe())
  }

  get hasPrivateChanges() {
    return this.privateView.active
  }

  rowsUrl() {
    const params = this.privateView.appendParams(new URLSearchParams({ view: this.view.id }))
    if (this.findQuery) params.set("q", this.findQuery)
    return `/pages/${this.tableId}/rows.json?${params}`
  }

  openFind() {
    this.findOpen = true
    this.toolbar.render()
    this.toolbar.focusFind?.()
  }

  closeFind() {
    if (!this.findOpen && !this.findQuery) return
    clearTimeout(this.findTimer)
    const hadQuery = Boolean(this.findQuery)
    this.findOpen = false
    this.findQuery = ""
    this.toolbar.render()
    if (hadQuery) this.reload()
    this.focus()
  }

  setFind(query) {
    const next = (query || "").trim()
    if (next === this.findQuery) return
    this.findQuery = next
    this.reload()
    this.toolbar.updateFindCount?.()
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
    this.summary = document.createElement("div")
    this.summary.className = "grid-summary"
    this.summary.hidden = true
    this.summaryRow = document.createElement("div")
    this.summaryRow.className = "grid-summary__row"
    this.summary.append(this.summaryRow)
    this.layer = document.createElement("div")
    this.layer.className = "grid-layer"
    vp.replaceChildren(this.head, this.body, this.summary, this.layer)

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
    // WebKit copies and pastes only where something is selected or editable,
    // unless these say the page has it in hand (Safari, a desktop shell).
    ;[ "beforecopy", "beforepaste" ].forEach(type => vp.addEventListener(type, event => { if (!this.editor) event.preventDefault() }))
    vp.addEventListener("click", event => this.followLink(event))
    vp.addEventListener("copy", event => this.copy(event))
    vp.addEventListener("paste", event => this.paste(event))
    vp.addEventListener("focusin", event => this.focusIn(event))
    ;[ "beforeinput", "input", "compositionend", "cut", "drop" ].forEach(type => vp.addEventListener(type, event => this.textIn(event)))
    new ResizeObserver(() => this.render()).observe(vp)
  }

  // Fields or view settings changed: lay the columns out again.
  reshape() {
    this.columns = columnsFor(this.fields, this.view)
    this.window = columnWindow(this.columns, this.viewport.scrollLeft, this.viewport.clientWidth)
    this.sortable = this.editable && this.view.sorts.length === 0 && !this.view.group_by
    this.viewport.setAttribute("role", this.view.group_by ? "treegrid" : "grid")
    this.applyRowHeight()
    this.keepEditorOnItsField()
    this.clampActive()
    this.toolbar.render()
    this.renderHead()
    this.renderSummary()
    if (this.display) this.body.style.height = `${this.display.count * this.rowHeight}px`
    this.repaint()
  }

  get rowHeightName() {
    const chosen = this.localRowHeight || this.view.row_height
    return ROW_HEIGHTS[chosen] ? chosen : "compact"
  }

  get rowHeight() {
    return ROW_HEIGHTS[this.rowHeightName]
  }

  applyRowHeight() {
    const name = this.rowHeightName
    this.ctx.wrapped = name !== "compact"
    this.element.classList.toggle("grid--height-compact", name === "compact")
    this.element.classList.toggle("grid--height-medium", name === "medium")
    this.element.classList.toggle("grid--height-tall", name === "tall")
  }

  async setRowHeight(name) {
    if (!ROW_HEIGHTS[name]) return { ok: false, errors: [ "Row height must be compact, medium or tall." ] }
    if (this.editable) {
      this.localRowHeight = null
      return this.saveView({ row_height: name })
    }
    this.localRowHeight = name
    this.reshape()
    return { ok: true, local: true }
  }

  get headHeight() {
    return this.head.offsetHeight || ROW_HEIGHT
  }

  get summaryHeight() {
    return this.summary && !this.summary.hidden ? (this.summary.offsetHeight || ROW_HEIGHT) : 0
  }

  // --- Rows and lines ---

  // Some rows could not be read: say so, with a way to try at once.
  loadTrouble() {
    this.troubled = true
    this.say("Could not load these rows. Trying again…", { label: "Try now", action: () => this.source.retryNow() })
  }

  // A read refused by the server: if a private filter or sort no longer fits
  // (e.g. a field was deleted or retyped), reset to the shared view and reload.
  loadError(errors, status) {
    if (status === 404) return this.lost()
    if (status === 422 && this.privateView.active) {
      this.privateView.reset()
      this.view = this.privateView.effective
      this.reshape()
      this.reload()
      this.say(`${errors.join(" ")} Private filters and sorts were reset.`)
      return
    }
    this.say(errors.join(" "))
  }

  loaded() {
    if (this.troubled && !this.source.failing) {
      this.troubled = false
      this.say("")
    }
    if (this.fields.length === 0 && this.source.fields) {
      this.fields = this.source.fields
      this.privateView.sync(this.privateView.saved, this.fields)
      this.view = this.privateView.effective
      this.reshape()
    }
    this.updateDisplay()
    this.repaint()
  }

  updateDisplay() {
    this.display = new Display(this.source.total, this.source.groups, this.collapsed, { groupFooters: this.hasActiveSummaries() })
    this.viewport.setAttribute("aria-rowcount", String(this.display.count + 1))
    this.body.style.height = `${this.display.count * this.rowHeight}px`
    this.clampActive()
    this.updateCount()
    this.updateBulkBar()
    this.updatePanelNav?.()
    this.toolbar.updateFindCount?.()
    this.renderSummary()
    this.showEmpty()
  }

  // A view with no rows says so where they would be, and what to do about it.
  showEmpty() {
    const empty = this.display.count === 0 && Boolean(this.source.fields) && !this.source.failing
    if (!empty) {
      this.empty?.remove()
      this.empty = null
      return
    }
    const searching = Boolean(this.findQuery)
    const filtered = this.view.filters.length > 0
    const text = searching ? `No rows match "${this.findQuery}".` : (filtered ? "No rows match this view's filters." : "No rows yet.")
    if (!this.empty) {
      this.empty = document.createElement("div")
      this.empty.className = "grid-empty"
    }
    const said = document.createElement("p")
    said.textContent = text
    this.empty.replaceChildren(said)
    if (searching) {
      const clear = document.createElement("button")
      clear.type = "button"
      clear.className = "button"
      clear.textContent = "Clear find"
      clear.addEventListener("click", () => this.closeFind())
      this.empty.append(clear)
    } else if (!filtered && this.editable) {
      const add = document.createElement("button")
      add.type = "button"
      add.className = "button button--primary"
      add.textContent = "Add the first row"
      add.addEventListener("click", () => this.addRow())
      this.empty.append(add)
    }
    if (!this.empty.isConnected) this.viewport.after(this.empty)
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
    const first = Math.floor(this.viewport.scrollTop / this.rowHeight)
    const last = first + Math.ceil(this.viewport.clientHeight / this.rowHeight) + BUFFER
    const index = line => this.display?.item(Math.min(line, Math.max(0, this.display.count - 1)))?.row ?? 0
    if (await this.source.refresh(index(Math.max(0, first - BUFFER)), Math.max(index(last), index(first)))) {
      this.hint(false)
      this.loaded()
    }
  }

  // Everything again from the server (the view's filters or order changed).
  // The undo history stays: its entries are keyed by row id.
  reload() {
    if (this.closed) return
    this.cancelFill?.()
    this.source.url = this.rowsUrl()
    this.source.clear()
    this.refused.clear()
    this.hint(false)
    // An open editor stays where it is, with its text; it saves by row id.
    if (!this.editor) {
      this.viewport.scrollTop = 0
      this.active = { r: Math.min(this.active.r, 0), c: this.active.c }
      this.anchor = { ...this.active }
    }
    this.source.load(Math.floor(this.viewport.scrollTop / this.rowHeight / BLOCK))
    this.repaint()
  }

  // Rows in one Page Up or Page Down.
  get page() {
    return Math.max(1, Math.floor((this.viewport.clientHeight - this.headHeight - this.summaryHeight) / this.rowHeight) - 1)
  }

  // Applies a filter or sort change privately for this member only.
  applyPrivate(patch) {
    const changed = this.privateView.apply(patch, this.fields)
    this.view = this.privateView.effective
    this.reshape()
    if (changed) this.reload()
  }

  // Discards private filter/sort overrides and returns to the shared view.
  resetPrivate() {
    if (!this.privateView.active) return
    this.privateView.reset()
    this.view = this.privateView.effective
    this.say("Reset to the shared view.")
    this.reshape()
    this.reload()
  }

  // Saves private filter/sort overrides to the shared view for everyone (editors only).
  async savePrivate() {
    if (!this.editable || !this.privateView.active) return
    const patch = this.privateView.savePatch()
    if (Object.keys(patch).length === 0) return this.resetPrivate()
    this.say("Saving for everyone…")
    const answer = await send("PATCH", `/pages/${this.tableId}/views/${this.view.id}`, { view: patch })
    if (!answer.ok) {
      this.say(`The view is not saved: ${answer.errors.join(" ")}`)
      return answer
    }
    const before = this.view
    this.privateView.reset()
    this.privateView.sync(answer.data.view, this.fields)
    this.view = this.privateView.effective
    this.say("Saved for everyone.")
    this.reshape()
    const query = [ "filters", "sorts", "group_by" ]
    if (query.some(key => JSON.stringify(before[key]) !== JSON.stringify(this.view[key]))) this.reload()
    return answer
  }

  // Saves view settings (optimistically); the rows reload when their
  // filters, order or grouping changed. Answers { ok, errors }.
  async saveView(patch) {
    const before = this.view
    const savedBefore = this.privateView.saved
    this.privateView.sync(applySettings(savedBefore, patch, this.fields), this.fields)
    this.view = this.privateView.effective
    this.reshape()
    const answer = await send("PATCH", `/pages/${this.tableId}/views/${this.view.id}`, { view: patch })
    if (!answer.ok) {
      this.privateView.sync(savedBefore, this.fields)
      this.view = this.privateView.effective
      this.reshape()
      this.say(`The view is not saved: ${answer.errors.join(" ")}`)
      return answer
    }
    this.privateView.sync(answer.data.view, this.fields)
    this.view = this.privateView.effective
    const query = [ "filters", "sorts", "group_by" ]
    if (query.some(key => JSON.stringify(before[key]) !== JSON.stringify(this.view[key]))) this.reload()
    else this.reshape()
    return answer
  }

  // The fields or this view changed elsewhere: read both again.
  async reloadShape() {
    const answer = await get(`/pages/${this.tableId}/views/${this.view.id}.json`)
    if (!answer.ok) return
    const before = this.view
    this.fields = answer.data.fields
    this.privateView.sync(answer.data.view, this.fields)
    this.view = this.privateView.effective
    const query = [ "filters", "sorts", "group_by" ]
    const changed = query.some(key => JSON.stringify(before[key]) !== JSON.stringify(this.view[key]))
    this.reshape()
    changed ? this.reload() : this.refreshVisible()
  }

}

Object.assign(Grid.prototype, render, selection, fillHandle, keys, groups, footer, tasks, bulk, summary, editing, clipboard, header, rowActions, changes)
