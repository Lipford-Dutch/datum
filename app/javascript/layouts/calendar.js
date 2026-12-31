import { LayoutHost } from "layouts/host"
import { LayoutToolbar } from "layouts/toolbar"
import { startDrag } from "layouts/drag"
import { openPanel, closePopup, element } from "grid/menu"
import { phone } from "phone"
import {
  addDays, daysBetween, dayKey, dayOf, fromKey, startOf, today, valueOn, timeOf, weekStartOf,
  dayName, shortName, monthName, weekdayName
} from "layouts/dates"

const SHOWN = { month: 3, week: 12 } // entries in a day before "+3 more"
const DAY_PAGE = 50 // rows a day's list loads and shows at a time
const LIST_SHOWN = 3 // entries a day shows in the phone's list before "+N more"

// A calendar: rows on the days of a month or a week by the view's date
// field, spanning to its end date field when it has one. Only the rows in
// the days on screen are read. The range is in the URL (?month=2026-11 or
// ?week=2026-11-23). Weeks start on the workspace's day. Dragging an entry
// to a day changes its date (and its end date by as many days), keeping
// its time of day; dragging the end of a spanning entry changes the end
// date. Rows with no date are listed beside it and drag onto a day. By
// keyboard: arrows move between days, Enter opens a day's rows (each with a
// Move to date control), or on an empty day adds a row there.
export class Calendar extends LayoutHost {
  constructor(root, options) {
    super(root, options)
    this.rows = []
    this.undated = []
    this.undatedTotal = 0
    this.readRange()
    this.toolbar = new LayoutToolbar(this.el.toolbar, this)
    this.toolbar.render()
    this.narrow = phone() // a phone: a list by day, under the month as a small strip
    this.narrowed = () => this.load()
    this.narrow.addEventListener("change", this.narrowed)
    this.el.body.addEventListener("keydown", event => this.key(event))
    this.el.body.addEventListener("dblclick", event => this.doubleClick(event))
    this.load()
  }

  destroy() {
    this.narrow.removeEventListener("change", this.narrowed)
    this.laterObserver?.disconnect()
    super.destroy()
  }

  // --- The range ---

  readRange() {
    const params = new URLSearchParams(window.location.search)
    const week = params.get("week"), month = params.get("month")
    if (week && /^\d{4}-\d{2}-\d{2}$/.test(week)) {
      this.mode = "week"
      this.anchor = weekStartOf(week, this.weekStart)
    } else {
      this.mode = "month"
      this.anchor = month && /^\d{4}-\d{2}$/.test(month) ? `${month}-01` : `${today().slice(0, 7)}-01`
    }
    this.focusDay ||= this.inRange(today()) ? today() : this.anchor
  }

  writeRange() {
    const url = new URL(window.location.href)
    url.searchParams.delete("month")
    url.searchParams.delete("week")
    url.searchParams.set(this.mode, this.mode === "month" ? this.anchor.slice(0, 7) : this.anchor)
    window.history.replaceState(window.history.state, "", url)
  }

  // The days on screen, from the first week start to the last week's end.
  get days() {
    const first = this.mode === "month" ? weekStartOf(this.anchor, this.weekStart) : this.anchor
    const last = this.mode === "month" ? addDays(weekStartOf(this.monthEnd, this.weekStart), 6) : addDays(this.anchor, 6)
    return Array.from({ length: daysBetween(first, last) + 1 }, (_, k) => addDays(first, k))
  }

  get monthEnd() {
    const end = fromKey(this.anchor)
    end.setMonth(end.getMonth() + 1, 0)
    return dayKey(end)
  }

  inRange(day) {
    const days = this.days
    return day >= days[0] && day <= days[days.length - 1]
  }

  go(step) {
    if (this.mode === "month") {
      const next = fromKey(this.anchor)
      next.setMonth(next.getMonth() + step, 1)
      this.anchor = dayKey(next)
      this.focusDay = this.anchor
    } else {
      this.anchor = addDays(this.anchor, 7 * step)
      this.focusDay = addDays(this.focusDay, 7 * step)
    }
    this.moved()
  }

  goToday() {
    this.focusDay = today()
    this.anchor = this.mode === "month" ? `${today().slice(0, 7)}-01` : weekStartOf(today(), this.weekStart)
    this.moved()
  }

  setMode(mode) {
    this.mode = mode
    this.anchor = mode === "month" ? `${this.focusDay.slice(0, 7)}-01` : weekStartOf(this.focusDay, this.weekStart)
    this.moved()
  }

  // To a day maybe outside the range: the range follows it.
  goToDay(day) {
    this.focusDay = day
    if (this.inRange(day) && (this.mode === "week" || day.slice(0, 7) === this.anchor.slice(0, 7))) return this.focusOn(day)
    this.anchor = this.mode === "month" ? `${day.slice(0, 7)}-01` : weekStartOf(day, this.weekStart)
    this.moved()
  }

  moved() {
    this.writeRange()
    this.rows = []
    this.draw()
    this.load({ focus: true })
  }

  findRow(id) {
    return this.rows.find(row => row.id === id) || this.undated.find(row => row.id === id)
  }

  rowOrder() {
    return [ ...this.rows, ...this.undated ]
  }

  // --- Reading ---

  get startField() { return this.field(this.view.date_field) }

  // Dated by a formula: its dates are worked out, so entries do not move.
  get fixedDates() { return this.startField?.type === "formula" }
  get fixedNote() {
    return `${this.startField.name} is a formula, so its dates are worked out from other fields. Change those to move a row to another day.`
  }
  get endField() { return this.field(this.view.end_date_field) }

  get calendarUrl() {
    return `/pages/${this.tableId}/views/${this.view.id}/calendar.json`
  }

  // The rows in the days on screen, a page of 500 at a time, and the first
  // rows with no date. A read that a write or a new range overtook is dropped.
  async load({ focus = false } = {}) {
    if (this.closed) return
    if (!this.fields.length) await this.readFields()
    if (this.closed) return
    const range = this.days
    const from = startOf(range[0]), to = startOf(addDays(range[range.length - 1], 1))
    const query = this.privateView.appendParams(new URLSearchParams({ from, to }))
    const token = this.readStarted()
    const rows = []
    let total = 0
    // A phone's list reads the first page only, and the next as it scrolls
    // (loadLaterDays): rows come earliest first, so the days up to the last
    // row read are whole.
    const onePage = this.narrow.matches
    do {
      query.set("offset", rows.length)
      const answer = await this.read(`${this.calendarUrl}?${query}`)
      if (!this.readCurrent(token)) return
      if (!answer.ok) {
        if (answer.status === 404) return this.lost()
        if (answer.status === 422 && this.privateView.active) {
          this.privateView.reset()
          this.view = this.privateView.effective
          this.updateExport()
          this.toolbar.render()
          this.say(`${answer.errors.join(" ")} Private filters and sorts were reset.`)
          return this.load({ focus })
        }
        // In place of the days (M6: dated or filtered by a field that shows data this member may not see).
        this.rows = []
        this.undated = []
        this.undatedTotal = 0
        this.problem = answer.errors.join(" ")
        return this.draw()
      }
      rows.push(...answer.data.rows)
      total = answer.data.total
      if (answer.data.rows.length === 0) break
    } while (rows.length < total && !onePage)
    const undatedQuery = this.privateView.appendParams(new URLSearchParams({ undated: 1, offset: 0 }))
    const undated = this.startField ? await this.read(`${this.calendarUrl}?${undatedQuery}`) : null
    if (!this.readCurrent(token)) return
    this.problem = null
    this.rows = rows
    this.total = total
    this.range = { from, to }
    if (undated?.ok) [ this.undated, this.undatedTotal ] = [ undated.data.rows, undated.data.total ]
    this.readDone(token)
    this.draw()
    if (focus) this.focusOn(this.focusDay)
  }

  // On a phone, rows not read yet: the next page of the range, earliest first.
  get partial() {
    return this.rows.length < (this.total || 0)
  }

  // The last day whose rows are all read (the day of the last row read is
  // whole only when nothing is left).
  get wholeThrough() {
    if (!this.partial) return null
    const last = this.rows[this.rows.length - 1]
    return dayOf(last?.values[this.startField.key])
  }

  async loadLaterDays() {
    if (!this.partial || this.loadingLater) return
    this.loadingLater = true
    const token = this.readStarted()
    const query = this.privateView.appendParams(new URLSearchParams({ ...this.range, offset: this.rows.length }))
    const answer = await this.read(`${this.calendarUrl}?${query}`)
    this.loadingLater = false
    if (!this.readCurrent(token) || !answer.ok) return
    const known = new Set(this.rows.map(row => row.id))
    this.rows = [ ...this.rows, ...answer.data.rows.filter(row => !known.has(row.id)) ]
    this.total = answer.data.rows.length ? answer.data.total : this.rows.length
    this.readDone(token)
    const top = window.scrollY
    this.draw()
    window.scrollTo(0, top)
  }

  async readFields() {
    const answer = await this.read(`/pages/${this.tableId}/views/${this.view.id}.json`)
    if (!answer.ok || this.closed) return
    this.fields = answer.data.fields
    this.syncSavedView(answer.data.view, this.fields)
    this.toolbar.render()
  }

  // The next rows with no date ("Show more").
  async loadUndated() {
    const known = new Set(this.undated.map(row => row.id))
    const query = this.privateView.appendParams(new URLSearchParams({ undated: 1, offset: this.undated.length }))
    const answer = await this.read(`${this.calendarUrl}?${query}`)
    if (!answer.ok || this.closed) return
    this.undated = [ ...this.undated, ...answer.data.rows.filter(row => !known.has(row.id)) ]
    this.undatedTotal = answer.data.total
    this.drawUndated()
  }

  clear() {
    this.rows = []
    this.undated = []
    this.undatedTotal = 0
    this.draw()
  }

  // { day => [{ row, starts, ends, spans }] } for the days on screen.
  get byDay() {
    const days = new Map(this.days.map(day => [ day, [] ]))
    const start = this.startField, end = this.endField
    this.rows.forEach(row => {
      const first = dayOf(row.values[start.key])
      if (!first) return
      const finish = end && dayOf(row.values[end.key])
      const last = finish && finish > first ? finish : first
      for (let day = first, k = 0; day <= last && k < 1000; day = addDays(day, 1), k++) {
        days.get(day)?.push({ row, starts: day === first, ends: day === last, spans: last !== first })
      }
    })
    return days
  }

  // --- Drawing ---

  draw() {
    this.drawHead()
    if (!this.startField) {
      this.el.body.replaceChildren(element("p", { className: "muted", text: this.editable
        ? "This calendar has no date field to place rows by. Choose one above (Choose a date field)."
        : "This calendar has no date field yet." }))
      this.el.undated.replaceChildren()
      this.el.undated.closest(".calendar-undated")?.classList.add("calendar-undated--empty")
      return
    }
    if (this.problem) {
      this.el.body.replaceChildren(element("p", { className: "muted", role: "status", text: this.problem }))
      this.el.undated.replaceChildren()
      this.el.undated.closest(".calendar-undated")?.classList.add("calendar-undated--empty")
      return
    }
    // Drawn again whole, then focus goes back to the day or entry that had it.
    const had = this.el.body.contains(document.activeElement) ? document.activeElement : null
    const day = had?.closest("[data-day]")?.dataset.day, entry = had?.dataset.row
    this.narrow.matches ? this.drawList() : this.drawGrid()
    if (this.fixedDates && this.editable) this.el.body.prepend(element("p", { className: "muted label calendar-note", text: this.fixedNote }))
    this.drawUndated()
    if (entry && day) this.el.body.querySelector(`[data-day="${day}"] [data-row="${entry}"]`)?.focus()
    else if (day) this.focusOn(day)
  }

  drawHead() {
    const days = this.days
    this.el.title.textContent = this.mode === "month" ? monthName(this.anchor) : `${shortName(days[0])} – ${shortName(days[days.length - 1])}`
    this.el.monthMode.setAttribute("aria-pressed", String(this.mode === "month"))
    this.el.weekMode.setAttribute("aria-pressed", String(this.mode === "week"))
    this.el.previous.setAttribute("aria-label", this.mode === "month" ? "Previous month" : "Previous week")
    this.el.next.setAttribute("aria-label", this.mode === "month" ? "Next month" : "Next week")
  }

  drawGrid() {
    const days = this.days, byDay = this.byDay
    if (!this.inRange(this.focusDay)) this.focusDay = days[0]
    const grid = element("div", { className: `calendar-grid calendar-grid--${this.mode}`, role: "grid", "aria-label": this.el.title.textContent,
      "aria-readonly": this.editable ? null : "true", "aria-keyshortcuts": "ArrowUp ArrowDown ArrowLeft ArrowRight Home End PageUp PageDown Enter" })
    grid.append(element("div", { className: "calendar-grid__row calendar-grid__row--head", role: "row" },
      ...days.slice(0, 7).map(day => element("div", { className: "calendar-grid__weekday label muted", role: "columnheader", text: weekdayName(day) }))))
    for (let week = 0; week < days.length; week += 7) {
      grid.append(element("div", { className: "calendar-grid__row", role: "row" }, ...days.slice(week, week + 7).map(day => this.dayCell(day, byDay.get(day)))))
    }
    this.el.body.replaceChildren(grid)
  }

  dayCell(day, entries) {
    const outside = this.mode === "month" && day.slice(0, 7) !== this.anchor.slice(0, 7)
    const count = entries.length
    const cell = element("div", {
      className: `calendar-day${outside ? " calendar-day--outside" : ""}${day === today() ? " calendar-day--today" : ""}`,
      role: "gridcell", tabindex: day === this.focusDay ? "0" : "-1", "data-day": day,
      "aria-label": `${dayName(day)}, ${count === 1 ? "1 row" : `${count} rows`}`
    })
    cell.append(element("span", { className: "calendar-day__number label", "aria-hidden": "true", text: String(Number(day.slice(8))) }))
    const shown = SHOWN[this.mode]
    const visible = count > shown + 1 ? entries.slice(0, shown) : entries
    visible.forEach(entry => cell.append(this.entryElement(entry, day)))
    if (visible.length < count) {
      cell.append(element("button", { type: "button", className: "button button--quiet calendar-day__more", tabindex: "-1", text: `+${count - visible.length} more`,
        onclick: event => this.openDay(day, event.currentTarget) }))
    }
    cell.addEventListener("click", event => {
      if (event.target === cell || event.target.classList.contains("calendar-day__number")) this.focusOn(day)
    })
    return cell
  }

  entryElement({ row, starts, ends, spans }, day) {
    const time = starts ? timeOf(this.startField, row.values[this.startField.key]) : ""
    const entry = element("button", {
      type: "button", tabindex: "-1", "data-row": row.id, "data-entry-day": day,
      className: `calendar-entry${spans ? " calendar-entry--spans" : ""}${spans && !starts ? " calendar-entry--continues" : ""}${spans && !ends ? " calendar-entry--goes-on" : ""}`
    }, time ? element("span", { className: "calendar-entry__time", text: time }) : null, ...this.cardBody(row))
    entry.addEventListener("click", () => this.openRow(row))
    if (this.editable && !this.fixedDates) {
      entry.addEventListener("pointerdown", event => {
        if (event.target.closest("[data-end]")) return
        this.drag(event, entry, row, "start", day)
      })
    }
    if (this.editable) {
      if (spans && ends && this.endField?.type !== "formula") {
        const handle = element("span", { className: "calendar-entry__end", "data-end": row.id, title: "Drag to change the end date", "aria-hidden": "true" })
        handle.addEventListener("pointerdown", event => this.drag(event, entry, row, "end", day))
        entry.append(handle)
      }
    }
    return entry
  }

  // The phone's calendar: the days with rows, each a list, under the month
  // as a small strip (month mode).
  // Each day shows LIST_SHOWN entries, then "+N more", which opens the day
  // (read from the server DAY_PAGE at a time). Only the rows read so far
  // are drawn; the next page comes as the list's end is reached.
  drawList() {
    const byDay = this.byDay
    const through = this.wholeThrough
    const days = this.days.filter(day => byDay.get(day).length && (this.mode === "week" || day.slice(0, 7) === this.anchor.slice(0, 7)) &&
      (!through || day <= through))
    const list = element("div", { className: "calendar-list" })
    if (this.mode === "month") list.append(this.monthStrip(byDay, through))
    days.forEach(day => {
      const all = byDay.get(day)
      const whole = day !== through
      const heading = element("h3", { className: "calendar-list__day", id: `calendar-day-${day}` },
        element("button", { type: "button", className: "button button--quiet", "data-day": day, text: dayName(day), onclick: event => this.openDay(day, event.currentTarget) }))
      const entries = element("ul", { className: "calendar-list__entries" },
        ...all.slice(0, LIST_SHOWN).map(entry => element("li", {}, this.entryElement(entry, day))))
      entries.querySelectorAll("button").forEach(button => button.removeAttribute("tabindex"))
      if (all.length > LIST_SHOWN || !whole) {
        const left = all.length - LIST_SHOWN
        entries.append(element("li", {}, element("button", { type: "button", className: "button button--quiet calendar-list__more",
          text: whole ? `+${left} more` : "More rows on this day", "aria-label": `${whole ? `${left} more rows` : "More rows"} on ${dayName(day)}`,
          onclick: event => this.openDay(day, event.currentTarget) })))
      }
      list.append(heading, entries)
    })
    if (days.length === 0 && !this.partial) list.append(element("p", { className: "muted", text: this.mode === "month" ? "No rows this month." : "No rows this week." }))
    if (this.partial) {
      const later = element("button", { type: "button", className: "button calendar-list__later", text: "Show later days", onclick: () => this.loadLaterDays() })
      list.append(later)
      this.laterObserver?.disconnect()
      this.laterObserver = new IntersectionObserver(seen => seen.some(entry => entry.isIntersecting) && this.loadLaterDays())
      this.laterObserver.observe(later)
    }
    this.el.body.replaceChildren(list)
  }

  // The month at a glance: each day with rows is a button that goes to its
  // place in the list below; the others are only numbers.
  monthStrip(byDay, through) {
    const days = this.days
    const strip = element("div", { className: "calendar-strip", role: "group", "aria-label": `Days of ${monthName(this.anchor)} with rows` })
    strip.append(...days.slice(0, 7).map(day => element("span", { className: "calendar-strip__weekday label muted", "aria-hidden": "true", text: weekdayName(day).slice(0, 1) })))
    days.forEach(day => {
      const count = through && day > through ? 0 : byDay.get(day).length // not read yet: only a number
      const outside = day.slice(0, 7) !== this.anchor.slice(0, 7)
      const number = String(Number(day.slice(8)))
      const isToday = day === today() ? " calendar-strip__day--today" : ""
      if (outside || count === 0) {
        strip.append(element("span", { className: `calendar-strip__day${isToday}`, "aria-hidden": "true", text: outside ? "" : number }))
        return
      }
      strip.append(element("button", { type: "button", className: `calendar-strip__day calendar-strip__day--rows${isToday}`, text: number,
        "aria-label": `${dayName(day)}, ${day === through ? "rows" : count === 1 ? "1 row" : `${count} rows`}`,
        onclick: () => {
          const heading = this.el.body.querySelector(`#calendar-day-${day}`)
          heading?.scrollIntoView({ block: "start", behavior: window.matchMedia("(prefers-reduced-motion: reduce)").matches ? "auto" : "smooth" })
          heading?.querySelector("button")?.focus({ preventScroll: true })
        } }))
    })
    return strip
  }

  drawUndated() {
    const items = this.undated.map(row => {
      const entry = element("button", { type: "button", className: "calendar-entry", "data-row": row.id }, ...this.cardBody(row))
      entry.addEventListener("click", () => this.openRow(row))
      const line = element("li", { className: "calendar-undated__item" }, entry)
      if (this.editable && !this.fixedDates) {
        entry.addEventListener("pointerdown", event => this.drag(event, entry, row, "start", null))
        line.append(element("button", { type: "button", className: "button button--quiet", text: "Set a date", "aria-label": `Set a date for ${row.title || "Untitled"}`,
          onclick: event => this.openMoveTo(row, event.currentTarget) }))
      }
      return line
    })
    const empty = items.length === 0
    this.el.undated.closest(".calendar-undated")?.classList.toggle("calendar-undated--empty", empty)
    if (empty) items.push(element("li", { className: "muted label", text: "Every row has a date." }))
    if (this.undated.length < this.undatedTotal) {
      items.push(element("li", {}, element("button", { type: "button", className: "button button--quiet", text: `Show more (${this.undatedTotal - this.undated.length})`,
        onclick: () => this.loadUndated() })))
    }
    this.el.undated.replaceChildren(...items)
  }

  // --- Days and keys ---

  dayElement(day) {
    return this.el.body.querySelector(`[role=gridcell][data-day="${day}"]`)
  }

  focusOn(day) {
    this.focusDay = day
    this.el.body.querySelectorAll("[role=gridcell][tabindex='0']").forEach(cell => cell.setAttribute("tabindex", "-1"))
    const cell = this.dayElement(day)
    if (!cell) return
    cell.setAttribute("tabindex", "0")
    cell.focus()
  }

  key(event) {
    const cell = event.target.closest?.("[role=gridcell]")
    if (!cell || event.target !== cell) return
    const day = cell.dataset.day
    const steps = { ArrowLeft: -1, ArrowRight: 1, ArrowUp: -7, ArrowDown: 7 }
    if (steps[event.key]) this.goToDay(addDays(day, steps[event.key]))
    else if (event.key === "Home") this.goToDay(weekStartOf(day, this.weekStart))
    else if (event.key === "End") this.goToDay(addDays(weekStartOf(day, this.weekStart), 6))
    else if (event.key === "PageUp" || event.key === "PageDown") this.go(event.key === "PageUp" ? -1 : 1)
    else if (event.key === "Enter" || event.key === " ") this.byDay.get(day)?.length ? this.openDay(day, cell) : this.addOn(day)
    else return
    event.preventDefault()
  }

  doubleClick(event) {
    const cell = event.target.closest("[role=gridcell]")
    if (cell && !event.target.closest("[data-row], button")) this.addOn(cell.dataset.day)
  }

  // A day's rows, read from the server DAY_PAGE at a time in a list that scrolls (more come as
  // it scrolls to its end, or with Show more): each opens, and (for an
  // editor) has a Move to date control; and adding a row on the day.
  openDay(day, anchor) {
    openPanel({ anchor, returnTo: this.dayElement(day) || anchor, title: dayName(day), build: (body, popup) => {
      const list = element("ul", { className: "popup__list calendar-day-list" })
      const more = element("button", { type: "button", className: "button button--quiet calendar-day-list__more", text: "Loading…" })
      const query = this.privateView.appendParams(new URLSearchParams({ from: startOf(day), to: startOf(addDays(day, 1)), limit: DAY_PAGE }))
      let shown = 0, loading = false
      const showMore = async () => {
        if (loading || !more.parentElement) return
        loading = true
        query.set("offset", shown)
        const answer = await this.read(`${this.calendarUrl}?${query}`)
        loading = false
        if (!answer.ok) return (more.textContent = "Could not load this day's rows. Try again")
        answer.data.rows.forEach(row => list.insertBefore(this.dayLine(row, day, popup), more.parentElement))
        shown += answer.data.rows.length
        const left = answer.data.total - shown
        if (shown === 0) list.replaceChildren(element("li", { className: "muted", text: "No rows on this day." }))
        else if (left > 0 && answer.data.rows.length) more.textContent = `Show more (${left})`
        else more.parentElement.remove()
      }
      more.addEventListener("click", showMore)
      list.addEventListener("scroll", () => {
        if (more.isConnected && list.scrollTop + list.clientHeight >= list.scrollHeight - 40) showMore()
      })
      list.append(element("li", {}, more))
      showMore()
      body.append(list)
      if (this.editable && this.fixedDates) body.append(element("p", { className: "muted label", text: this.fixedNote }))
      if (this.editable && !this.fixedDates) {
        body.append(element("button", { type: "button", className: "button", "data-sends": "", text: "Add a row on this day", onclick: ({ currentTarget }) => {
          popup.close({ refocus: false })
          this.addOn(day, currentTarget)
        } }))
      }
    } })
  }

  dayLine(row, day, popup) {
    const open = element("button", { type: "button", className: "button button--quiet", text: row.title || "Untitled", onclick: () => {
      popup.close({ refocus: false })
      this.openRow(row)
    } })
    const line = element("li", { className: "popup__row", "data-row": row.id }, open)
    if (this.editable && !this.fixedDates) line.append(...this.moveToControls(row, day, popup))
    return line
  }

  moveToControls(row, day, popup) {
    const input = element("input", { type: "date", className: "input", "aria-label": `Move ${row.title || "Untitled"} to date` })
    input.value = day || today()
    const move = element("button", { type: "button", className: "button", text: "Move", "aria-label": `Move ${row.title || "Untitled"} to the date chosen`, onclick: () => {
      if (!input.value) return
      popup.close({ refocus: false })
      this.moveRow(row, input.value, "start").then(() => this.focusOn(this.inRange(input.value) ? input.value : this.focusDay))
    } })
    return [ input, move ]
  }

  openMoveTo(row, anchor) {
    openPanel({ anchor, title: `Set a date for ${row.title || "Untitled"}`, build: (body, popup) => {
      body.append(element("div", { className: "popup__row" }, ...this.moveToControls(row, this.focusDay, popup)))
    } })
  }

  // --- Moving ---

  drag(event, entry, row, part, fromDay) {
    startDrag(event, { host: this, item: entry, over: (x, y) => this.dropAt(x, y), drop: day => this.dropped(row, part, fromDay, day), done: () => this.markDrop(null) })
  }

  dropAt(x, y) {
    const cell = document.elementFromPoint(x, y)?.closest("[data-day]")
    const day = cell && this.el.body.contains(cell) ? cell.dataset.day : null
    this.markDrop(cell)
    return day
  }

  markDrop(cell) {
    this.el.body.querySelectorAll(".calendar-day--drop").forEach(el => el.classList.remove("calendar-day--drop"))
    cell?.classList.add("calendar-day--drop")
  }

  dropped(row, part, fromDay, day) {
    if (part === "start" && fromDay === day) return this.release()
    this.moveRow(row, day, part, fromDay)
  }

  // part "start": the row to day (dragged from fromDay, one of its days:
  // as many days on), its end date by as many days (a row from the undated
  // list keeps no end). part "end": the end date to day. At once on
  // screen; then through the write path, and back with the server's
  // sentence when refused.
  async moveRow(row, day, part, fromDay = null) {
    const start = this.startField, end = this.endField
    const oldStart = row.values[start.key] ?? null
    const oldEnd = end ? row.values[end.key] ?? null : null
    const values = {}
    if (part === "end") {
      const first = dayOf(oldStart)
      if (first && day < first) return this.say("The end date cannot be before the date.") || this.release()
      values[end.key] = valueOn(end, oldEnd || oldStart, day)
    } else {
      const first = dayOf(oldStart)
      const shift = first ? daysBetween(fromDay || first, day) : 0
      values[start.key] = valueOn(start, oldStart, first ? addDays(first, shift) : day)
      if (end && oldEnd && first) values[end.key] = valueOn(end, oldEnd, addDays(dayOf(oldEnd), shift))
    }
    const expected = Object.fromEntries(Object.keys(values).map(key => [ key, row.values[key] ?? null ]))
    const before = { values: row.values, rows: this.rows, undated: this.undated, undatedTotal: this.undatedTotal }
    row.values = { ...row.values, ...values }
    if (!this.rows.includes(row)) this.rows = [ ...this.rows, row ]
    if (this.undated.includes(row)) {
      this.undated = this.undated.filter(other => other !== row)
      this.undatedTotal -= 1
    }
    this.draw()

    this.startWrite()
    const answer = await this.writeValues(row.id, values, expected)
    if (answer.ok) {
      // The stored values (a time comes back in UTC); drawn again only if a day differs.
      const days = values => JSON.stringify([ start, end ].filter(Boolean).map(field => dayOf(values[field.key])))
      const shown = days(row.values)
      row.values = { ...row.values, ...answer.data.row.values }
      if (days(row.values) !== shown) this.draw()
      this.say(part === "end" ? `${row.title || "Untitled"} now ends on ${dayName(day)}.` : `${row.title || "Untitled"} is moved to ${dayName(dayOf(row.values[start.key]))}.`)
    } else {
      Object.assign(this, { rows: before.rows, undated: before.undated, undatedTotal: before.undatedTotal })
      row.values = before.values
      this.draw()
      this.say(`Not moved: ${answer.errors.join(" ")}`)
    }
    this.endWrite()
  }

  // A new row on day, opened beside the calendar to name it.
  async addOn(day, button) {
    if (!this.editable) return
    if (this.fixedDates) return this.say(this.fixedNote)
    closePopup()
    this.startWrite()
    const row = await this.addRow({ [this.startField.key]: valueOn(this.startField, null, day) }, button)
    if (row) {
      this.rows = [ ...this.rows, row ]
      this.draw()
      this.focusDay = day
      this.openRow(row)
      this.returnFocus = null // closing the panel comes back to the new row
    }
    this.endWrite()
  }
}
