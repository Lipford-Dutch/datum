import { RowSource, BLOCK } from "grid/rows"
import { Display } from "grid/display"
import { columnsFor } from "grid/columns"
import { cellFor } from "grid/cells"
import { Toolbar } from "grid/toolbar"
import { closePopup, element } from "grid/menu"
import { listen } from "grid/live"
import { applySettings } from "grid/view_settings"
import { PrivateView } from "grid/private_view"
import { get, send } from "grid/api"
import { patchView } from "grid/view_patch"

// The grid on a phone (M14): the same view's rows, from the same JSON in the
// same blocks of 200, as a list of cards. Each card is a row's title and the
// view's first few visible fields, and opens the row's page. Only the cards
// on screen (and BUFFER either side) are in the page, so 10,000 rows scroll
// as quickly as in the grid. Filters, sorts and grouping open as sheets
// (the grid's Toolbar); building fields and laying out the view are left to
// a larger screen.
export const CARD_HEIGHT = 96 // px, a card and the gap below it; a group's heading too
const BUFFER = 6
const FIELDS_ON_CARD = 3

export class RowList {
  constructor(root, options) {
    this.element = root
    Object.assign(this, options) // tableId, view, members, editable, memberId, el
    this.privateView = new PrivateView(this.memberId, this.tableId, this.view)
    this.view = this.privateView.effective
    this.fields = []
    this.members = new Map(options.members.map(member => [ member.id, member ]))
    this.ctx = { members: this.members, editable: false }
    this.drawn = new Map() // line => element
    this.list = this.el.list
    this.build()
    this.toolbar = new Toolbar(this.el.toolbar, this)
    this.toolbar.phone = true
    this.toolbar.render()
    this.source = new RowSource(this.rowsUrl(), {
      onLoad: () => this.loaded(),
      onError: (errors, status) => this.loadError(errors, status),
      onFailed: () => {
        this.troubled = true
        this.say("Could not load these rows. Trying again…", { label: "Try now", action: () => this.source.retryNow() })
      }
    })
    // Back from a row's page: the list where it was (this history entry's place).
    this.restoreTop = this.savedPlace()
    this.source.load(Math.floor((this.restoreTop || 0) / CARD_HEIGHT / BLOCK))
    this.listening = listen(this.tableId, this)
    this.updateExport()
  }

  // Where the list is scrolled, kept per history entry for this tab, so
  // opening a row and coming back finds the same place.
  get placeKey() {
    const entry = history.state?.turbo?.restorationIdentifier || location.href
    return `datum.list.${entry}.${this.tableId}.${this.view.id}`
  }

  savedPlace() {
    try {
      const top = Number(sessionStorage.getItem(this.placeKey))
      return top > 0 ? top : null
    } catch { return null }
  }

  savePlace() {
    try { sessionStorage.setItem(this.placeKey, String(Math.round(this.list.scrollTop))) } catch {}
  }

  destroy() {
    this.closed = true
    this.source.close()
    this.resizing.disconnect()
    closePopup()
    clearTimeout(this.soonTimer)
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

  build() {
    this.list.hidden = false
    this.list.setAttribute("role", "list")
    this.body = element("div", { className: "row-list__body" })
    this.list.replaceChildren(this.body)
    let queued = false
    this.list.addEventListener("scroll", () => {
      if (queued) return
      queued = true
      requestAnimationFrame(() => {
        queued = false
        this.render()
        if (this.restoreTop === null) this.savePlace()
      })
    })
    this.resizing = new ResizeObserver(() => this.render())
    this.resizing.observe(this.list)
  }

  loadError(errors, status) {
    if (status === 404) return this.lost()
    if (status === 422 && this.privateView.active) {
      this.privateView.reset()
      this.view = this.privateView.effective
      this.updateExport()
      this.toolbar.render()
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
      this.updateExport()
      this.toolbar.render()
    }
    this.display = new Display(this.source.total, this.source.groups, new Set())
    this.body.style.height = `${this.display.count * CARD_HEIGHT}px`
    if (this.restoreTop !== null) {
      this.list.scrollTop = this.restoreTop
      this.restoreTop = null
    }
    const count = this.source.total
    this.el.count.textContent = count === 1 ? "1 row" : `${count.toLocaleString()} rows`
    this.repaint()
  }

  // The first few fields the view shows, after the title.
  get cardFields() {
    return columnsFor(this.fields, this.view).list.map(column => column.field).filter(field => !field.primary).slice(0, FIELDS_ON_CARD)
  }

  // --- Drawing ---

  repaint() {
    this.drawn.forEach(el => el.remove())
    this.drawn.clear()
    this.render()
  }

  render() {
    if (!this.display) return
    const count = this.display.count
    const top = this.list.scrollTop
    const first = Math.max(0, Math.floor(top / CARD_HEIGHT) - BUFFER)
    const last = Math.min(count - 1, Math.ceil((top + this.list.clientHeight) / CARD_HEIGHT) + BUFFER)
    for (const [ line, el ] of this.drawn) {
      if (line < first || line > last || el.dataset.filled !== "true") {
        el.remove()
        this.drawn.delete(line)
      }
    }
    for (let line = first; line <= last; line++) {
      if (this.drawn.has(line)) continue
      const el = this.line(line)
      this.drawn.set(line, el)
      this.body.append(el)
    }
    if (count === 0) this.body.replaceChildren(this.emptyState())
    else this.body.querySelector(".row-list__empty")?.remove()
  }

  // No rows: why, as the grid says it, and Reset when a filter of this
  // member's own hides them (#102).
  emptyState() {
    const filtered = this.view.filters.length > 0
    const empty = element("div", { className: "row-list__empty" },
      element("p", { className: "muted", text: filtered ? "No rows match this view's filters." : "No rows yet." }))
    if (filtered && this.privateView.hasFilters) {
      empty.append(element("button", { type: "button", className: "button", text: "Reset", onclick: () => this.resetPrivate() }))
    }
    return empty
  }

  line(line) {
    const item = this.display.item(line)
    const el = element("div", { className: "row-list__line", role: "listitem" })
    el.style.transform = `translateY(${line * CARD_HEIGHT}px)`
    if (item.group) {
      el.classList.add("row-list__group")
      el.dataset.filled = "true"
      const group = item.group
      el.append(element("h2", { className: "row-list__heading" },
        element("span", { text: group.more ? "More groups" : this.groupName(group) }),
        element("span", { className: "label muted", text: group.count === 1 ? "1 row" : `${group.count} rows` })))
      return el
    }
    const row = this.source.row(item.row)
    el.dataset.filled = String(Boolean(row))
    el.setAttribute("aria-setsize", String(this.source.total))
    el.setAttribute("aria-posinset", String(item.row + 1))
    el.append(row ? this.card(row) : element("div", { className: "row-card row-card--loading", "aria-label": "Loading" }))
    return el
  }

  groupName(group) {
    const field = this.fields.find(f => f.key === this.view.group_by?.field)
    if (!field || group.value === null || group.value === undefined || group.value === "") return "Empty"
    const holder = element("span")
    cellFor(field).draw(holder, group.value, field, this.ctx, null)
    return holder.textContent || String(group.value)
  }

  // A row's card: a link to its page. A value works out to an error shows
  // its sentence on the card, since a phone has no tooltip to hover.
  card(row) {
    const card = element("a", { className: "row-card", href: `/pages/${row.id}`, "data-row": row.id },
      element("span", { className: "row-card__title", text: row.title || "Untitled" }))
    this.cardFields.forEach(field => {
      const value = element("span", { className: "row-card__value" })
      cellFor(field).draw(value, row.values[field.key], field, this.ctx, row)
      // The card is one link, to the row: what a cell draws as its own (a linked row) is only text here.
      value.querySelectorAll("a").forEach(link => link.replaceWith(element("span", { className: link.className }, ...link.childNodes)))
      if (value.classList.contains("grid-cell__error")) value.textContent = `Error: ${value.title}`
      if (!value.textContent.trim() && !value.querySelector("img, input")) value.textContent = "Empty"
      card.append(element("span", { className: "row-card__field" }, element("span", { className: "row-card__name", text: `${field.name}: ` }), value))
    })
    return card
  }

  say(text, action = null) {
    const status = this.el.status
    status.replaceChildren(text)
    if (action) status.append(" ", element("button", { type: "button", className: "button button--quiet", text: action.label, onclick: action.action }))
  }

  // --- Adding a row: it opens on its own page, to fill in. ---

  async addRow() {
    const answer = await send("POST", `/pages/${this.tableId}/rows`, { values: {} })
    if (!answer.ok) return this.say(`Not added: ${answer.errors.join(" ")}`)
    window.Turbo.visit(`/pages/${answer.data.row.id}`)
  }

  // --- The view's settings, through the grid's Toolbar ---

  // The view's "Export this view to CSV" link exports it as this member has
  // it, as the grid's does.
  updateExport() {
    if (this.element.classList.contains("grid--embedded")) return
    const link = document.querySelector(`.view-export a[href*="/views/${this.view.id}/export"]`)
    if (!link) return
    link.dataset.saved ||= link.getAttribute("href")
    const params = this.privateView.appendParams(new URLSearchParams())
    link.setAttribute("href", params.size ? `${link.dataset.saved}?${params}` : link.dataset.saved)
  }

  applyPrivate(patch) {
    const changed = this.privateView.apply(patch, this.fields)
    this.view = this.privateView.effective
    this.updateExport()
    this.toolbar.render()
    if (changed) this.reload()
  }

  resetPrivate() {
    if (!this.privateView.active) return
    this.privateView.reset()
    this.view = this.privateView.effective
    this.updateExport()
    this.say("Reset to the shared view.")
    this.toolbar.render()
    this.reload()
  }

  async savePrivate() {
    if (!this.editable || !this.privateView.active) return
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
    this.privateView.sync(answer.data.view, this.fields)
    this.view = this.privateView.effective
    this.updateExport()
    this.say("Saved for everyone.")
    this.toolbar.render()
    this.reload()
    return answer
  }

  async saveView(patch) {
    const savedBefore = this.privateView.saved
    this.privateView.sync(applySettings(savedBefore, patch, this.fields), this.fields)
    this.view = this.privateView.effective
    const answer = await patchView(this.tableId, this.view.id, patch, { left: () => this.closed })
    if (this.closed) return answer
    if (!answer.ok) {
      this.privateView.sync(savedBefore, this.fields)
      this.view = this.privateView.effective
      this.say(`The view is not saved: ${answer.errors.join(" ")}`)
      return answer
    }
    this.privateView.sync(answer.data.view, this.fields)
    this.view = this.privateView.effective
    this.reload()
    return answer
  }

  reload() {
    if (this.closed) return
    this.source.url = this.rowsUrl()
    this.source.clear()
    this.restoreTop = null
    this.list.scrollTop = 0
    this.savePlace()
    this.source.load(0)
  }

  async reloadShape() {
    const answer = await this.read(`/pages/${this.tableId}/views/${this.view.id}.json`)
    if (!answer.ok || this.closed) return
    this.fields = answer.data.fields
    this.privateView.sync(answer.data.view, this.fields)
    this.view = this.privateView.effective
    this.updateExport()
    this.toolbar.render()
    this.reload()
  }

  // --- Live: any change reads the cards on screen again. ---

  heard(signal) {
    if (signal.event === "closed") return this.lost()
    if (signal.event === "task") return
    if (signal.event === "fields" || (signal.event === "view" && signal.view === this.view.id && signal.by !== this.memberId)) {
      return this.soon(() => this.reloadShape())
    }
    if (signal.event !== "view") this.soon(() => this.refreshVisible())
  }

  soon(action) {
    clearTimeout(this.soonTimer)
    this.soonTimer = setTimeout(action, 150)
  }

  async refreshVisible() {
    if (this.closed || !this.display) return
    const first = Math.floor(this.list.scrollTop / CARD_HEIGHT)
    const last = first + Math.ceil(this.list.clientHeight / CARD_HEIGHT) + BUFFER
    const index = line => this.display.item(Math.min(line, Math.max(0, this.display.count - 1)))?.row ?? 0
    if (await this.source.refresh(index(Math.max(0, first - BUFFER)), Math.max(index(last), index(first)))) this.loaded()
  }

  checkTask() {}

  lost() {
    if (this.closed) return
    this.closed = true
    this.editable = false
    this.element.dataset.live = "closed"
    this.listening?.then(subscription => subscription.unsubscribe())
    this.source.clear()
    this.body.replaceChildren()
    this.drawn.clear()
    this.say("This table is no longer available to you. Reload the page to see what you can.")
  }
}
