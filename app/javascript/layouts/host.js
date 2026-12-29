import { cable } from "@hotwired/turbo-rails"
import { cellFor } from "grid/cells"
import { applySettings } from "grid/view_settings"
import { PrivateView } from "grid/private_view"
import { get, send } from "grid/api"
import { patchView } from "grid/view_patch"
import { closePopup, element } from "grid/menu"
import { phone } from "phone"
import { leaveRow, settleRow } from "row_forms"

// The settings that add or take out one item of a list (View::LIST_CHANGES),
// applied here as the server applies them, so the change shows at once.
const LIST_CHANGES = {
  show_on_cards: [ "card_fields", true ], hide_on_cards: [ "card_fields", false ],
  hide_columns: [ "hidden_columns", true ], show_columns: [ "hidden_columns", false ],
  collapse_columns: [ "collapsed_columns", true ], expand_columns: [ "collapsed_columns", false ]
}

function withListChanges(view, patch) {
  const next = { ...view }
  Object.entries(LIST_CHANGES).forEach(([ op, [ list, add ] ]) => {
    if (!patch[op]) return
    delete next[op]
    next[list] = add ? [ ...new Set([ ...next[list], ...patch[op] ]) ] : next[list].filter(item => !patch[op].includes(item))
  })
  return next
}

// The same value, a time written with an offset (as a drag sends it) and in
// UTC (as it is stored) included.
const TIME = /^\d{4}-\d{2}-\d{2}T/
function sameValue(a, b) {
  if (typeof a === "string" && typeof b === "string" && TIME.test(a) && TIME.test(b)) return Date.parse(a) === Date.parse(b)
  return JSON.stringify(a ?? null) === JSON.stringify(b ?? null)
}

// What a board and a calendar share: the view and its fields, saving the
// view's settings (as the grid does), a card's values drawn by the grid's
// cell registry, the row's page in the side panel, writing a row's values
// through the endpoint the grid writes with, and the table's live stream.
// Board and Calendar extend it; each draws its own layout.
export class LayoutHost {
  constructor(root, options) {
    this.element = root
    Object.assign(this, options) // tableId, view, members, editable, memberId, el
    this.privateView = new PrivateView(this.memberId, this.tableId, this.view)
    this.view = this.privateView.effective
    this.updateExport()
    this.fields = []
    this.members = new Map(options.members.map(member => [ member.id, member ]))
    this.ctx = { members: this.members, editable: this.editable }
    this.listening = this.listen()
    document.documentElement.classList.add("has-layout") // no back-swipe while a board or calendar is shown
    // Turning a phone or resizing the window past the phone's width (M14).
    this.media = phone()
    this.resized = () => this.phoneChanged()
    this.media.addEventListener("change", this.resized)
  }

  // Left for another page: no timer, listener or late answer of this
  // layout's does anything more (Board and Calendar drop their own too).
  destroy() {
    this.closed = true
    this.readToken = null
    this.media.removeEventListener("change", this.resized)
    document.documentElement.classList.remove("has-layout")
    closePopup()
    clearTimeout(this.soonTimer)
    this.listening?.then(subscription => subscription.unsubscribe())
  }

  field(key) {
    return this.fields.find(field => field.key === key)
  }

  get primary() {
    return this.fields.find(field => field.primary)
  }

  say(text) {
    this.el.status.textContent = text
  }

  // --- The view's settings ---

  // Reads JSON for as long as this view is open (grid/api).
  read(url) {
    return get(url, { left: () => this.closed })
  }

  get hasPrivateChanges() {
    return this.privateView.active
  }

  syncSavedView(savedView, fields = this.fields) {
    this.privateView.sync(savedView, fields)
    this.view = this.privateView.effective
    this.updateExport()
  }

  // The view's "Export this view to CSV" link exports it as this member has
  // it: their own filters and sorts, as the grid's does.
  updateExport() {
    const link = document.querySelector(`.view-export a[href*="/views/${this.view.id}/export"]`)
    if (!link) return
    link.dataset.saved ||= link.getAttribute("href")
    const params = this.privateView.appendParams(new URLSearchParams())
    link.setAttribute("href", params.size ? `${link.dataset.saved}?${params}` : link.dataset.saved)
  }

  applyPrivate(patch) {
    this.unpin?.()
    const changed = this.privateView.apply(patch, this.fields)
    this.view = this.privateView.effective
    this.updateExport()
    this.toolbar.render()
    if (changed) this.load()
  }

  resetPrivate() {
    if (!this.privateView.active) return
    this.unpin?.()
    this.privateView.reset()
    this.view = this.privateView.effective
    this.updateExport()
    this.say("Reset to the shared view.")
    this.toolbar.render()
    this.load()
  }

  async savePrivate() {
    if (!this.editable || !this.privateView.active) return
    this.unpin?.()
    const patch = this.privateView.savePatch()
    if (Object.keys(patch).length === 0) return this.resetPrivate()
    this.say("Saving for everyone…")
    const answer = await patchView(this.tableId, this.view.id, patch, { left: () => this.closed })
    if (this.closed) return answer
    if (!answer.ok) {
      this.say(`The view is not saved: ${answer.errors.join(" ")}`)
      return answer
    }
    this.privateView.reset()
    this.syncSavedView(answer.data.view, this.fields)
    this.say("Saved for everyone.")
    this.toolbar.render()
    this.load()
    return answer
  }

  // Saves settings (shown at once); the layout loads again when what it
  // reads changed. Answers { ok, errors }, as the grid's does.
  async saveView(patch) {
    this.unpin?.()
    const savedBefore = this.privateView.saved
    this.syncSavedView(withListChanges(applySettings(savedBefore, patch, this.fields), patch), this.fields)
    this.toolbar.render()
    const answer = await patchView(this.tableId, this.view.id, patch, { left: () => this.closed })
    if (this.closed) return answer
    if (!answer.ok) {
      this.syncSavedView(savedBefore, this.fields)
      this.toolbar.render()
      this.say(`The view is not saved: ${answer.errors.join(" ")}`)
      return answer
    }
    this.syncSavedView(answer.data.view, this.fields)
    this.toolbar.render()
    this.load()
    return answer
  }

  // The fields or this view changed elsewhere: read both again.
  async reloadShape() {
    const answer = await this.read(`/pages/${this.tableId}/views/${this.view.id}.json`)
    if (!answer.ok || this.closed) return
    this.fields = answer.data.fields
    this.syncSavedView(answer.data.view, this.fields)
    this.toolbar.render()
    this.load()
  }

  // --- Cards ---

  // The fields shown on a card, after its title.
  get cardFields() {
    return this.view.card_fields.map(key => this.field(key)).filter(Boolean)
  }

  // A row's title and its card fields, each drawn by its field type.
  cardBody(row) {
    const title = element("span", { className: "card__title", text: row.title || "Untitled" })
    const values = this.cardFields.map(field => {
      const value = row.values[field.key]
      if (value === null || value === undefined || value === false || (Array.isArray(value) && value.length === 0)) return null
      const cell = cellFor(field)
      const holder = element("span", { className: "card__value", title: field.name })
      cell.draw(holder, value, field, this.ctx, row)
      const fieldClass = cell.numeric ? "card__field card__field--numeric" : "card__field"
      return element("span", { className: fieldClass }, element("span", { className: "visually-hidden", text: `${field.name}: ` }), holder)
    })
    return [ title, ...values ]
  }

  // --- Writing ---

  // Changes values of a row through Rows::Write; expected are the values
  // shown, so a value someone else changed first answers 409 with a sentence.
  writeValues(id, values, expected) {
    return send("PATCH", `/pages/${id}/values`, { values, expected })
  }

  // Adds a row with values; answers it, or says why not and answers null.
  async addRow(values) {
    const answer = await send("POST", `/pages/${this.tableId}/rows`, { values })
    if (answer.ok) return answer.data.row
    this.say(`Not added: ${answer.errors.join(" ")}`)
    return null
  }

  // On a phone a row opens as its page: one open beside the layout goes
  // there, its changes saved (row_forms.js).
  async phoneChanged() {
    this.toolbar.render()
    if (!this.media.matches || this.el.panel.hidden) return
    const row = await settleRow(this.el.panelFrame) || this.returnRow
    window.Turbo.visit(`/pages/${row}`)
  }

  // --- The side panel ---

  // On a phone the row's page opens full screen instead (M14), so the back
  // gesture comes back to the layout.
  async openRow(row, { keepFocus = false } = {}) {
    if (this.media.matches) return window.Turbo.visit(`/pages/${row.id}`)
    const opener = document.activeElement
    if (!this.el.panel.hidden && !(await leaveRow(this.el.panelFrame))) return
    const { panel, panelFrame, panelLink, panelTitle } = this.el
    panelTitle.textContent = row.title || "Untitled"
    panelLink.href = `/pages/${row.id}`
    panelFrame.src = `/pages/${row.id}`
    panel.hidden = false
    if (!keepFocus) this.returnFocus = opener
    this.returnRow = row.id
    this.element.classList.add("layout--panel-open")
    this.updatePanelNav()
    if (!keepFocus) this.el.panelClose.focus()
  }

  rowOrder() {
    return []
  }

  updatePanelNav() {
    const { panel, panelPrev, panelNext, panelPos } = this.el
    if (!panel || panel.hidden || !panelPrev || !panelNext) return
    const list = this.rowOrder()
    const index = list.findIndex(row => row.id === this.returnRow)
    if (index < 0 || list.length === 0) {
      panelPrev.disabled = true
      panelNext.disabled = true
      if (panelPos) panelPos.textContent = ""
      return
    }
    panelPrev.disabled = index <= 0
    panelNext.disabled = index >= list.length - 1
    if (panelPos) panelPos.textContent = `${index + 1} of ${list.length.toLocaleString()}`
  }

  async stepRow(delta) {
    if (!this.el.panel || this.el.panel.hidden || this.steppingRow) return
    const list = this.rowOrder()
    const index = list.findIndex(row => row.id === this.returnRow)
    const next = list[index + delta]
    if (index < 0 || !next) return
    this.steppingRow = true
    try {
      await this.openRow(next, { keepFocus: true })
      if (document.activeElement?.disabled && this.el.panel.contains(document.activeElement)) {
        this.el.panelClose.focus()
      }
    } finally {
      this.steppingRow = false
    }
  }

  // Closes the panel once its row's changes are saved.
  async closeRow() {
    if (this.el.panel.hidden || !(await leaveRow(this.el.panelFrame))) return
    const { panel, panelFrame } = this.el
    if (panel.hidden) return
    panel.hidden = true
    // A fresh, empty frame: a row page still on its way lands in the old one, not on this page.
    const fresh = panelFrame.cloneNode(false)
    fresh.removeAttribute("src")
    fresh.removeAttribute("complete")
    fresh.removeAttribute("busy")
    panelFrame.replaceWith(fresh)
    this.el.panelFrame = fresh
    this.element.classList.remove("layout--panel-open")
    // Back where it was, or to the row's card when the layout was drawn again meanwhile.
    const back = this.returnFocus?.isConnected ? this.returnFocus : this.element.querySelector(`[data-row="${this.returnRow}"]`)
    back?.focus()
  }

  // --- Live ---

  // Small signals on the table's stream; the layout reads its rows again
  // (a burst makes one read). While the member drags, the read waits for
  // the drop, so nothing moves under the pointer.
  listen() {
    let connectedBefore = false
    return cable.subscribeTo({ channel: "TableChannel", table_id: this.tableId }, {
      connected: () => {
        this.element.dataset.live = "connected"
        if (connectedBefore) this.soon()
        connectedBefore = true
      },
      disconnected: () => { this.element.dataset.live = "disconnected" },
      received: signal => this.heard(signal)
    })
  }

  heard(signal) {
    if (signal.event === "closed") return this.lost()
    if (signal.event === "task") return
    if (signal.event === "fields") return this.soon(() => this.reloadShape())
    if (signal.event === "view") {
      if (signal.view === this.view.id && signal.by !== this.memberId) this.soon(() => this.reloadShape())
      return
    }
    if (this.alreadyShown(signal)) return
    this.soon()
  }

  // Our own change coming back, already on screen: nothing to read.
  alreadyShown({ event, row: id, changed, by }) {
    if (by !== this.memberId || !id) return false
    const row = this.findRow(id)
    if (!row) return false
    if (event === "moved") return true
    return event === "changed" && Object.entries(changed).every(([ key, value ]) => sameValue(row.values[key], value))
  }

  soon(action = () => this.load()) {
    clearTimeout(this.soonTimer)
    this.soonTimer = setTimeout(() => {
      if (this.dragging || this.writing) this.held = action
      else action()
    }, 150)
  }

  // --- Reads and writes in order ---

  // A read of the layout's rows: it counts only while no write began after
  // it, because its answer may hold the rows as they were before the write.
  readStarted() {
    this.readToken = Symbol("read")
    return this.readToken
  }

  readCurrent(token) {
    return token === this.readToken
  }

  // A read drawn: counted on the element (data-reads), which tests wait on.
  readDone(token) {
    if (token !== this.readToken) return
    this.readToken = null
    this.element.dataset.reads = String(Number(this.element.dataset.reads || 0) + 1)
  }

  // A write begins: a read on its way is dropped and made again after it.
  startWrite() {
    this.writing = true
    if (this.readToken) {
      this.readToken = null
      this.held ||= () => this.load()
    }
  }

  endWrite() {
    this.writing = false
    this.release()
  }

  // After a drop or a write: what was heard meanwhile is read now.
  release() {
    const held = this.held
    this.held = null
    held?.()
  }

  lost() {
    if (this.closed) return
    this.closed = true
    this.editable = false
    this.element.dataset.live = "closed"
    this.listening?.then(subscription => subscription.unsubscribe())
    this.clear()
    this.say("This table is no longer available to you. Reload the page to see what you can.")
  }
}
