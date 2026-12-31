import { RowSource, BLOCK } from "grid/rows"
import { Display } from "grid/display"
import { columnsFor, columnWindow } from "grid/columns"
import { Toolbar } from "grid/toolbar"
import { closePopup } from "grid/menu"
import { listen } from "grid/live"
import { PrivateView, DROPPED } from "grid/private_view"
import { get } from "grid/api"
import { patchView } from "grid/view_patch"
import { confirm } from "confirm"
import { GridHistory } from "grid/history"
import fillHandle from "grid/fill_handle"
import editing from "grid/editing"
import givenBack from "grid/given_back"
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
import saving from "grid/saving"
import find from "grid/find"

import { ROW_HEIGHT, ROW_HEIGHTS, BUFFER } from "grid/constants"

// The view settings the rows are read with: a change reads them again.
const QUERY = [ "filters", "sorts", "group_by" ]
const RESET = "Your own changes to this view were reset."

// The grid of one view. This class wires it together: the page structure,
// the row source, the columns, and saving the view. The rest is in modules
// mixed into it, each for one job: drawing (render), the active cell and
// selection (selection), keys and the pointer (keys), group headings
// (groups), the footer and its summaries (summary), editing, the clipboard,
// the fill handle, the header, row actions, changing many rows (bulk),
// background tasks (tasks), live changes and Find (find).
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
      saveFiles: (field, ops) => this.saveFiles(field, ops),
      saveLinks: (field, ops) => this.saveLinks(field, ops), // M6: the link editor
      left: () => this.closed,
      tableId: this.tableId,
      rowOf: () => this.editing && (this.source.find(this.editing.rowId) || this.editing.row)
    }
    this.active = { r: 0, c: 0 }
    this.anchor = { r: 0, c: 0 }
    this.rendered = new Map()
    this.collapsed = new Set()
    this.addings = new Set() // new rows on their way (held_keys.js); adding is the one that takes the keys
    this.saving = new Map() // changes the server has not answered yet (grid/saving)
    this.refused = new Map() // "row:key" => sentence, from the last paste or clear
    this.findQuery = ""
    this.findOpen = false
    this.findMatches = null // { list, total, more, cells }: see grid/find
    this.findCurrent = -1

    this.viewport = this.el.viewport
    this.build()
    this.toolbar = new Toolbar(this.el.toolbar, this)
    this.reshape()
    this.source = new RowSource(this.rowsUrl(), {
      onLoad: (_block, heard) => {
        this.loaded()
        heard.forEach(change => this.applyChange(change))
      },
      onError: (errors, status) => this.loadError(errors, status),
      onFailed: () => this.loadTrouble()
    })
    this.source.load(0)
    this.listening = listen(this.tableId, this)
    this.updateExport()
    this.findKey = event => {
      if ((event.metaKey || event.ctrlKey) && !event.altKey && !event.shiftKey && event.key.toLowerCase() === "f") {
        if (this.element.classList.contains("grid--embedded") && !this.element.contains(document.activeElement)) return
        event.preventDefault()
        this.openFind()
      }
    }
    document.addEventListener("keydown", this.findKey)
  }

  // Left for another page or layout: no timer, observer or late answer of
  // this grid's does anything more.
  destroy() {
    this.closed = true
    this.leaving = true
    this.addings.forEach(held => this.endAdding(held, "Not saved: the grid was closed before the new row was there."))
    this.source.close()
    this.task = null
    this.resizing.disconnect()
    clearTimeout(this.taskTimer)
    clearTimeout(this.soonTimer)
    clearTimeout(this.shapeTimer)
    clearTimeout(this.summaryTimer)
    clearTimeout(this.findTimer)
    clearTimeout(this.findRefresh)
    document.removeEventListener("keydown", this.findKey)
    this.cancelFill?.()
    this.history = null
    closePopup()
    this.listening?.then(subscription => subscription.unsubscribe())
  }

  // Reads JSON for as long as this view is open (grid/api).
  read(url) {
    return get(url, { left: () => this.closed })
  }

  get hasPrivateChanges() {
    return this.privateView.active
  }

  rowsUrl() {
    const params = this.privateView.appendParams(new URLSearchParams({ view: this.view.id }))
    return `/pages/${this.tableId}/rows.json?${params}`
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
    this.resizing = new ResizeObserver(() => this.render())
    this.resizing.observe(vp)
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
    this.findColumnsChanged()
  }

  get rowHeightName() {
    return ROW_HEIGHTS[this.view.row_height] ? this.view.row_height : "compact"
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

  // #102: only for this member until saved for everyone, as every view setting is.
  setRowHeight(name) {
    if (ROW_HEIGHTS[name]) this.applyPrivate({ row_height: name })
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

  // A read refused by the server: if a private filter, sort or group no
  // longer fits (e.g. a field was deleted or retyped), reset to the shared
  // view and reload.
  loadError(errors, status) {
    if (status === 404) return this.lost()
    if (status === 422 && this.privateView.active) {
      this.privateView.reset()
      this.view = this.privateView.effective
      this.reshape()
      this.updateExport()
      this.reload()
      this.say(`${errors.join(" ")} ${RESET}`)
      return
    }
    this.say(errors.join(" "))
  }

  loaded() {
    this.keepUnsaved()
    if (this.troubled && !this.source.failing) {
      this.troubled = false
      this.say("")
    }
    if (this.fields.length === 0 && this.source.fields) {
      this.fields = this.source.fields
      const dropped = this.privateView.sync(this.privateView.saved, this.fields)
      this.view = this.privateView.effective
      this.reshape()
      this.updateExport()
      if (dropped) this.say(DROPPED)
    }
    // A new row above the active cell pushes it down; it stays on its row.
    const stay = this.addings.size && Number(this.rendered.get(this.active.r)?.dataset.row)
    this.updateDisplay()
    const line = stay ? this.lineOfRow(stay) : null
    if (line !== null && line !== this.active.r && !this.editor) {
      this.active = { r: line, c: this.active.c }
      this.anchor = { ...this.active }
    }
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
    const filtered = this.view.filters.length > 0
    const text = filtered ? "No rows match this view's filters." : "No rows yet."
    if (!this.empty) {
      this.empty = document.createElement("div")
      this.empty.className = "grid-empty"
    }
    const said = document.createElement("p")
    said.textContent = text
    this.empty.replaceChildren(said)
    // #102: a filter of this member's own hides them; Reset brings back the view's.
    if (filtered && this.privateView.hasFilters) {
      const reset = document.createElement("button")
      reset.type = "button"
      reset.className = "button"
      reset.textContent = "Reset"
      reset.addEventListener("click", () => this.resetPrivate())
      this.empty.append(reset)
    }
    if (!filtered && this.editable) {
      const add = document.createElement("button")
      add.type = "button"
      add.className = "button button--primary"
      add.textContent = "Add the first row"
      add.dataset.sends = ""
      add.addEventListener("click", () => this.addRow(add))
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
    const { hints } = this
    if (await this.source.refresh(index(Math.max(0, first - BUFFER)), Math.max(index(last), index(first)))) {
      if (this.hints === hints) this.hint(false) // else a change came meanwhile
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
    this.refreshMatches()
  }

  // Rows in one Page Up or Page Down.
  get page() {
    return Math.max(1, Math.floor((this.viewport.clientHeight - this.headHeight - this.summaryHeight) / this.rowHeight) - 1)
  }

  // Applies a change to the view for this member only (#77, #102): any of
  // View#apply's settings, as the grid sends them.
  applyPrivate(patch) {
    const before = this.view
    const changed = this.privateView.apply(patch, this.fields)
    this.privateChanged(before, changed)
  }

  // The view as this member has it changed: lay it out again, and read the
  // rows (or only their summaries) again when what they show changed.
  privateChanged(before, rowsChanged) {
    this.view = this.privateView.effective
    this.reshape()
    this.updateExport()
    if (rowsChanged) this.reload()
    else if (JSON.stringify(before.summaries || {}) !== JSON.stringify(this.view.summaries || {})) this.refreshSummaries()
  }

  // Drops this member's own changes and returns to the shared view.
  resetPrivate() {
    if (!this.privateView.active) return
    const before = this.view
    this.privateView.reset()
    this.say("Reset to the shared view.")
    this.privateChanged(before, QUERY.some(key => JSON.stringify(before[key]) !== JSON.stringify(this.privateView.effective[key])))
  }

  // Saves every change of this member's own for everyone, in one request
  // (editors only; the server refuses a viewer).
  async savePrivate() {
    if (!this.editable || !this.privateView.active) return
    const patch = this.privateView.savePatch()
    if (Object.keys(patch).length === 0) return this.resetPrivate()
    // #103: a view with a public link: anyone with it will see the change.
    const confirmed = Boolean(this.privateView.saved?.public_link)
    if (confirmed &&
        !await confirm("Save for everyone? This view has a public link: anyone with it will see this change.", { action: "Save for everyone", danger: false })) return
    this.say("Saving for everyone…")
    const answer = await patchView(this.tableId, this.view.id, patch, { confirmed, left: () => this.closed })
    if (this.closed) return answer
    if (!answer.ok) {
      this.say(`The view is not saved: ${answer.errors.join(" ")}`)
      return answer
    }
    const before = this.view
    this.privateView.reset()
    this.privateView.sync(answer.data.view, this.fields)
    this.say("Saved for everyone.")
    this.privateChanged(before, QUERY.some(key => JSON.stringify(before[key]) !== JSON.stringify(this.privateView.effective[key])))
    return answer
  }

  // The view's "Export this view to CSV" link exports it as this member has it.
  updateExport() {
    if (this.element.classList.contains("grid--embedded")) return
    const link = document.querySelector(`.view-export a[href*="/views/${this.view.id}/export"]`)
    if (!link) return
    link.dataset.saved ||= link.getAttribute("href")
    const params = this.privateView.appendParams(new URLSearchParams())
    link.setAttribute("href", params.size ? `${link.dataset.saved}?${params}` : link.dataset.saved)
  }

  // The fields or this view changed elsewhere: read both again.
  async reloadShape() {
    const answer = await this.read(`/pages/${this.tableId}/views/${this.view.id}.json`)
    if (!answer.ok || this.closed) return
    const before = this.view
    this.fields = answer.data.fields
    const dropped = this.privateView.sync(answer.data.view, this.fields)
    this.view = this.privateView.effective
    const changed = QUERY.some(key => JSON.stringify(before[key]) !== JSON.stringify(this.view[key]))
    this.reshape()
    this.updateExport()
    changed ? this.reload() : this.refreshVisible()
    if (dropped) this.say(DROPPED)
  }

}

Object.assign(Grid.prototype, render, selection, fillHandle, keys, groups, footer, tasks, bulk, summary, saving, editing, givenBack, clipboard, header, rowActions, changes, find)
