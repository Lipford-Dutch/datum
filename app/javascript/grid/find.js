import { element } from "grid/menu"
import { get } from "grid/api"
import { groupKey } from "grid/display"

// Find in this table (#101): a find, not a filter. The rows stay as the
// view shows them; the server answers where the term shows in them (in the
// fields on screen, as the cells show their values), and Enter and
// Shift+Enter step through those matches in reading order, wrapping at the
// ends: the grid scrolls to each, loading its rows and opening its group,
// and makes it the active cell, while the keys stay in the Find bar. Escape
// closes Find and leaves the active cell on the last match; Ctrl+F opens it
// again with the same term. The matches are
// asked again when the rows change, as an edit or a signal says.
const WAIT = 150
const REFRESH_WAIT = 300

// Mixed into Grid.
export default {
  // Opens Find with the last term, selected, and its matches again.
  openFind() {
    if (!this.findOpen && this.findLast) this.setFind(this.findLast)
    this.findOpen = true
    this.toolbar.render()
    this.toolbar.focusFind?.()
  },

  closeFind() {
    if (!this.findOpen && !this.findQuery) return
    clearTimeout(this.findTimer)
    clearTimeout(this.findRefresh)
    this.findRequests = (this.findRequests || 0) + 1
    this.findOpen = false
    this.findLast = this.findQuery
    this.findQuery = ""
    this.findMatches = null
    this.findCurrent = -1
    this.toolbar.render()
    this.repaint()
    this.focus()
  },

  // The term typed; its matches are asked for.
  setFind(query) {
    const next = (query || "").trim()
    if (next === this.findQuery) return this.findLoading
    this.findQuery = next
    this.findMatches = null
    this.findCurrent = -1
    this.toolbar.updateFindCount?.()
    return this.loadMatches()
  },

  // Asks where the term shows. Keeps the current match when it is still
  // one; an answer overtaken by a later question is dropped.
  loadMatches() {
    const request = this.findRequests = (this.findRequests || 0) + 1
    if (!this.findQuery) {
      this.findMatches = null
      this.repaint()
      return (this.findLoading = Promise.resolve())
    }
    this.findKeys = this.columns.list.map(column => column.field.key).join()
    const params = this.privateView.appendParams(new URLSearchParams({ view: this.view.id, q: this.findQuery }))
    params.set("fields", JSON.stringify(this.columns.list.map(column => column.field.key)))
    this.findLoading = get(`/pages/${this.tableId}/rows/matches.json?${params}`).then(answer => {
      if (request !== this.findRequests) return
      const before = this.findMatches?.list[this.findCurrent]
      if (!answer.ok) {
        this.findMatches = { list: [], total: 0, more: false, cells: new Map(), error: answer.errors.join(" ") }
      } else {
        const { matches: list, total, more } = answer.data
        this.findMatches = { list, total, more, cells: new Map(list.map((match, k) => [ `${match.row}:${match.field}`, k ])) }
      }
      this.findCurrent = before ? this.findMatches.list.findIndex(match => match.row === before.row && match.field === before.field) : -1
      this.toolbar.updateFindCount?.()
      this.repaint()
    })
    return this.findLoading
  },

  // The rows, the view or the columns changed: the matches are asked again soon.
  refreshMatches() {
    if (!this.findQuery || this.closed) return
    clearTimeout(this.findRefresh)
    this.findRefresh = setTimeout(() => this.loadMatches(), REFRESH_WAIT)
  },

  // The columns on screen changed (a field shown or hidden, moved).
  findColumnsChanged() {
    if (this.findQuery && this.findKeys !== this.columns.list.map(column => column.field.key).join()) this.refreshMatches()
  },

  // "current", "match" or null for a row's cell.
  findMatch(rowId, key) {
    const k = this.findMatches?.cells.get(`${rowId}:${key}`)
    if (k === undefined) return null
    return k === this.findCurrent ? "current" : "match"
  },

  // Enter (step 1) or Shift+Enter (step -1): the next or previous match.
  async stepFind(step) {
    await this.findLoading
    const list = this.findMatches?.list
    if (!list?.length) return
    const k = this.findCurrent < 0 ? (step > 0 ? 0 : list.length - 1) : (this.findCurrent + step + list.length) % list.length
    this.findCurrent = k
    this.toolbar.updateFindCount?.()
    await this.showMatch(list[k])
  },

  // Makes a match the active cell, on screen, its group opened; the keys
  // stay where they are.
  async showMatch(match) {
    if (!this.display) return
    await this.source.ensure(match.place, match.place)
    const place = this.source.indexOf(match.row) ?? match.place
    const group = this.display.groups?.find(entry => place >= entry.start && place < entry.start + entry.count)
    if (group && this.collapsed.has(groupKey(group))) {
      this.collapsed.delete(groupKey(group))
      this.updateDisplay()
    }
    const line = this.display.lineOf(place)
    const c = this.columns.list.findIndex(column => column.field.key === match.field)
    if (line === null || c < 0) return
    this.closeProblem?.()
    this.active = { r: line, c }
    this.anchor = { ...this.active }
    this.clampActive()
    this.reveal()
    this.repaint()
  }
}

// The Find bar in the toolbar (mixed into Toolbar): the term, the count
// ("3 of 41") and Close.
export const findBar = {
  findControl() {
    if (!this.grid.findOpen) {
      return element("button", {
        type: "button", className: "button grid-toolbar__button",
        text: "Find", title: "Find in this table (Ctrl+F)",
        onclick: () => this.grid.openFind()
      })
    }
    if (!this.findBar) {
      const input = element("input", {
        type: "search", className: "input grid-find__input",
        placeholder: "Find in this table…", "aria-label": "Find in this table",
        title: "Enter: next match. Shift+Enter: previous. Escape: close."
      })
      const count = element("span", { className: "label muted grid-find__count", role: "status" })
      const close = element("button", {
        type: "button", className: "button button--quiet grid-find__close",
        text: "Close", "aria-label": "Close find", onclick: () => this.grid.closeFind()
      })
      input.addEventListener("input", () => {
        clearTimeout(this.grid.findTimer)
        this.grid.findTimer = setTimeout(() => this.grid.setFind(input.value), WAIT)
      })
      input.addEventListener("keydown", event => {
        if (event.key === "Escape") {
          event.preventDefault()
          this.grid.closeFind()
        } else if (event.key === "Enter" && !event.isComposing) {
          event.preventDefault()
          clearTimeout(this.grid.findTimer)
          this.grid.setFind(input.value)
          this.grid.stepFind(event.shiftKey ? -1 : 1)
        }
      })
      this.findInput = input
      this.findCount = count
      this.findBar = element("div", { className: "grid-find", role: "search", "aria-label": "Find in this table" }, input, count, close)
    }
    this.updateFindCount()
    return this.findBar
  },

  focusFind() {
    if (!this.findInput) return
    if (this.findInput.value !== this.grid.findQuery && !document.activeElement?.isSameNode(this.findInput)) {
      this.findInput.value = this.grid.findQuery
    }
    this.findInput.focus()
    this.findInput.select()
  },

  // "No matches", "41 matches", "3 of 41"; past the server's limit, "1,000+".
  updateFindCount() {
    if (!this.findCount) return
    const found = this.grid.findMatches
    if (!this.grid.findQuery || !found) {
      this.findCount.textContent = ""
      return
    }
    if (found.error) {
      this.findCount.textContent = found.error
      return
    }
    const total = `${found.total.toLocaleString()}${found.more ? "+" : ""}`
    const current = this.grid.findCurrent
    let text = "No matches"
    if (current >= 0) text = `${(current + 1).toLocaleString()} of ${total}`
    else if (found.total > 0) text = found.total === 1 && !found.more ? "1 match" : `${total} matches`
    this.findCount.textContent = text
  }
}
