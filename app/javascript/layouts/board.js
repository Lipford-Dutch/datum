import { LayoutHost } from "layouts/host"
import { LayoutToolbar } from "layouts/toolbar"
import { startDrag } from "layouts/drag"
import { send } from "grid/api"
import { openMenu, element } from "grid/menu"
import { choiceChip } from "grid/cells/select"

const NO_VALUE = "none" // View::NO_VALUE

// Puts parent's children in the order of nodes, moving only those out of
// place (so a node already in place, the focused card say, stays put), and
// takes out the rest.
function reconcile(parent, nodes) {
  nodes.forEach((node, index) => {
    const at = parent.children[index]
    if (at !== node) parent.insertBefore(node, at || null)
  })
  while (parent.children.length > nodes.length) parent.lastElementChild.remove()
}
const PAGE = 50 // Views::Board::PAGE

// A board: a column for each choice of the view's single select field and
// one for rows with none, each loading 50 cards at a time as it scrolls.
// Dragging a card to another column changes the field through the write
// path; dragging within a column reorders (only with no sort). Every move
// shows at once and goes back, with the server's sentence, when refused.
// By keyboard: arrows move between cards, Enter opens one, Shift+F10 (or
// the card's button) opens its menu: Move to a column, Move up and down.
export class Board extends LayoutHost {
  constructor(root, options) {
    super(root, options)
    this.columns = []
    this.toolbar = new LayoutToolbar(this.el.toolbar, this)
    this.toolbar.render()
    this.el.columns.addEventListener("keydown", event => this.key(event))
    this.el.columns.addEventListener("pointerdown", event => this.pan(event))
    this.buildSteps()
    this.load()
  }

  destroy() {
    this.observer?.disconnect()
    super.destroy()
  }

  // On a phone (M14) the board shows one column at a time; these step
  // between them, and say which one is shown. Hidden above a phone's width.
  buildSteps() {
    const step = (text, label, by) => element("button", { type: "button", className: "button", text, "aria-label": label, onclick: () => this.stepColumn(by) })
    this.previousStep = step("Previous", "Previous column", -1)
    this.nextStep = step("Next", "Next column", 1)
    this.stepLabel = element("p", { className: "board-steps__label label", "aria-live": "polite" })
    this.steps = element("div", { className: "board-steps", role: "group", "aria-label": "Columns" }, this.previousStep, this.stepLabel, this.nextStep)
    this.el.columns.closest(".layout-frame").before(this.steps)
    let queued = false
    this.el.columns.addEventListener("scroll", () => {
      if (queued) return
      queued = true
      requestAnimationFrame(() => {
        queued = false
        this.drawSteps()
      })
    })
  }

  // A card leaves out the field its column already shows as a chip.
  get cardFields() {
    return super.cardFields.filter(field => field.key !== this.groupKey)
  }

  get sectionsShown() {
    return [ ...this.el.columns.querySelectorAll(":scope > [data-column]") ]
  }

  // What Previous and Next step through: the columns, then "Add a column"
  // for an editor, so a phone can reach it too.
  get stepsShown() {
    return [ ...this.el.columns.querySelectorAll(":scope > [data-column], :scope > .board-add-column") ]
  }

  // The column most in view: the one whose start is nearest the scroll.
  get columnIndex() {
    const columns = this.el.columns, left = columns.scrollLeft
    const starts = this.stepsShown.map(section => section.offsetLeft - columns.offsetLeft)
    return starts.reduce((best, start, index) => (Math.abs(start - left) < Math.abs(starts[best] - left) ? index : best), 0)
  }

  stepColumn(by) {
    const sections = this.stepsShown
    const target = sections[Math.max(0, Math.min(sections.length - 1, this.columnIndex + by))]
    if (!target) return
    // At once, so a second press steps from where the first one went.
    this.el.columns.scrollTo({ left: target.offsetLeft - this.el.columns.offsetLeft, behavior: "instant" })
    this.drawSteps(target)
  }

  drawSteps(target) {
    const sections = this.stepsShown
    const index = target ? sections.indexOf(target) : this.columnIndex
    const section = sections[index]
    this.steps.hidden = sections.length < 2
    this.previousStep.disabled = index <= 0
    this.nextStep.disabled = index >= sections.length - 1
    this.stepLabel.textContent = section ? `${section.dataset.name} · ${index + 1} of ${sections.length}` : ""
  }

  // A finger moving sideways over the board scrolls its columns (the
  // browser pans only up and down here: touch-action pan-y), and on letting
  // go the columns settle on the nearest one, a column further when the
  // swipe was a long one. A press held still is a drag instead (drag.js).
  pan(event) {
    if (event.pointerType !== "touch") return
    const columns = this.el.columns
    const startX = event.clientX, startLeft = columns.scrollLeft
    let panning = false
    const move = moved => {
      if (moved.pointerId !== event.pointerId || this.dragging) return
      const dx = moved.clientX - startX
      if (!panning && Math.abs(dx) < 8) return
      panning = true
      columns.classList.add("is-panning")
      columns.scrollLeft = startLeft - dx
    }
    const end = () => {
      document.removeEventListener("pointermove", move)
      document.removeEventListener("pointerup", end)
      document.removeEventListener("pointercancel", end)
      if (!panning) return
      columns.classList.remove("is-panning")
      const starts = [ ...columns.children ].map(child => child.offsetLeft - columns.offsetLeft)
      const moved = columns.scrollLeft - startLeft
      let target = starts.reduce((best, left) => (Math.abs(left - columns.scrollLeft) < Math.abs(best - columns.scrollLeft) ? left : best), 0)
      if (Math.abs(moved) > 40 && Math.sign(target - startLeft) !== Math.sign(moved)) {
        target = (moved > 0 ? starts.find(left => left > startLeft + 1) : [ ...starts ].reverse().find(left => left < startLeft - 1)) ?? target
      }
      columns.scrollTo({ left: target, behavior: "smooth" })
    }
    document.addEventListener("pointermove", move)
    document.addEventListener("pointerup", end)
    document.addEventListener("pointercancel", end)
  }

  get sorted() {
    return this.view.sorts.length > 0
  }

  get groupField() {
    return this.groupKey ? this.field(this.groupKey) : null
  }

  choiceColumns() {
    return this.columns.filter(column => !column.hidden && column.id !== NO_VALUE)
  }

  rowOrder() {
    return this.columns.filter(column => !column.hidden && !column.collapsed).flatMap(column => column.rows || [])
  }

  findRow(id) {
    if (this.pinned?.row.id === id) return this.pinned.row
    for (const column of this.columns) {
      const row = column.rows?.find(other => other.id === id)
      if (row) return row
    }
  }

  column(id) {
    return this.columns.find(column => column.id === id)
  }

  // --- Reading ---

  // The columns with their counts and first cards; a column that had more
  // cards loaded reads as many again, so a live change keeps the place.
  // A read that a write overtook is dropped (and made again after it). A
  // row the member just added stays in view (pinned).
  boardUrl(extra = {}) {
    const params = this.privateView.appendParams(new URLSearchParams(extra))
    const query = params.toString()
    return `/pages/${this.tableId}/views/${this.view.id}/board.json${query ? `?${query}` : ""}`
  }

  async load() {
    if (this.closed) return
    const token = this.readStarted()
    const loaded = new Map(this.columns.map(column => [ column.id, column.rows?.length || 0 ]))
    const answer = await this.read(this.boardUrl())
    if (!this.readCurrent(token)) return
    if (!answer.ok) {
      if (answer.status === 404) return this.lost()
      if (answer.status === 422 && this.privateView.active) {
        this.privateView.reset()
        this.view = this.privateView.effective
        this.updateExport()
        this.toolbar.render()
        this.say(`${answer.errors.join(" ")} Private filters and sorts were reset.`)
        return this.load()
      }
      return this.refused(answer.errors.join(" "))
    }
    const columns = answer.data.columns.map(column => ({ ...column, rows: column.rows || null }))
    for (const column of columns) {
      const wanted = Math.min(loaded.get(column.id) || 0, 500)
      while (column.rows && column.rows.length < wanted && column.rows.length < column.count) {
        const more = await this.loadMore(column, { draw: false, limit: Math.min(PAGE, wanted - column.rows.length) })
        if (!this.readCurrent(token)) return // left, or overtaken by a write or a newer read
        if (!more) break
      }
    }
    if (!this.readCurrent(token)) return
    this.fields = answer.data.fields
    this.syncSavedView(answer.data.view, this.fields)
    this.groupKey = answer.data.field
    this.columns = columns
    this.keepPinned()
    this.readDone(token)
    this.toolbar.render()
    this.draw()
  }

  // The row the member just added, when its place in the view's order is
  // below the loaded part of its column: drawn at the column's foot (below
  // "Show more") with a note, apart from the loaded rows, until they move
  // on (add or move a card, change the view) or its place is loaded.
  keepPinned() {
    if (!this.pinned) return
    const id = this.pinned.row.id
    if (!this.column(this.pinned.column) || this.columns.some(column => column.rows?.some(row => row.id === id))) this.unpin()
  }

  pinnedIn(column) {
    return this.pinned?.column === column.id ? this.pinned.row : null
  }

  unpin() {
    this.pinned = null
  }

  async loadMore(column, { draw = true, limit = PAGE } = {}) {
    if (column.loading) return false
    column.loading = true
    const answer = await this.read(this.boardUrl({ column: column.id, offset: column.rows?.length || 0, limit }))
    column.loading = false
    if (this.closed) return false
    if (!answer.ok) {
      this.say(`Could not load more cards: ${answer.errors.join(" ")}`)
      return false
    }
    const known = new Set((column.rows || []).map(row => row.id))
    column.rows = [ ...(column.rows || []), ...answer.data.column.rows.filter(row => !known.has(row.id)) ]
    column.count = answer.data.column.count
    if (column.rows.some(row => row.id === this.pinnedIn(column)?.id)) this.unpin() // its place is loaded
    if (draw) this.draw()
    return answer.data.column.rows.length > 0
  }

  // The board cannot be read as it is (M6: its view filters or sorts by a
  // field that shows data this member may not see): the sentence, in place
  // of columns and counts.
  refused(sentence) {
    this.clear()
    this.el.columns.replaceChildren(element("p", { className: "muted board-empty", role: "status", text: sentence }))
  }

  clear() {
    this.columns = []
    this.clearDrawn()
    this.el.columns.replaceChildren()
  }

  // --- Drawing ---

  // The board is updated in place: a column's section and each card are
  // kept by id and only a card whose row changed is built again, and the
  // children are put in order without taking out the ones already in place.
  // So someone else's change, or the echo of the member's own, never takes
  // away their focus, an open menu's anchor or a column's scroll.
  draw() {
    const focused = document.activeElement?.closest?.("[data-row]")?.dataset.row
    this.sections ||= new Map()
    this.cards ||= new Map()
    if (!this.groupKey) {
      this.sections.clear()
      this.cards.clear()
      this.el.columns.replaceChildren(element("p", { className: "muted board-empty", text: this.editable
        ? "This board has no field for its columns. Choose a single select field above (Choose a field for columns)."
        : "This board has no field for its columns yet." }))
      return
    }
    const shown = this.columns.filter(column => !column.hidden)
    const nodes = shown.map(column => this.columnSection(column))
    if (this.editable && this.groupField) nodes.push(this.addColumnElement())
    reconcile(this.el.columns, nodes)
    const kept = new Set(this.columns.flatMap(column => (column.rows || []).map(row => row.id)))
    if (this.pinned) kept.add(this.pinned.row.id)
    this.cards.forEach((_, id) => kept.has(id) || this.cards.delete(id))
    if (focused && !this.el.columns.contains(document.activeElement)) this.cardElement(Number(focused))?.focus()
    this.observe()
    this.drawSteps()
  }

  clearDrawn() {
    this.sections?.clear()
    this.cards?.clear()
    this.addColumnEl = null
  }

  // A column's section, kept while it stays open or collapsed.
  columnSection(column) {
    const section = this.sections.get(column.id)
    if (this.renamingColumn === column.id && section) {
      const list = section.querySelector(".board-column__cards")
      if (list) reconcile(list, this.listItems(column))
      return section
    }
    if (!section || section.dataset.collapsed !== String(Boolean(column.collapsed)) || section.dataset.name !== column.name) {
      const fresh = this.columnElement(column)
      this.sections.set(column.id, fresh)
      return fresh
    }
    this.setCount(section.querySelector(".board-column__count"), column.count)
    const list = section.querySelector(".board-column__cards")
    if (list) reconcile(list, this.listItems(column))
    return section
  }

  setCount(el, count) {
    el.textContent = String(count)
    el.setAttribute("aria-label", count === 1 ? "1 row" : `${count} rows`)
  }

  columnElement(column) {
    const headingId = `board-column-${column.id}`
    const count = element("span", { className: "board-column__count label muted" })
    this.setCount(count, column.count)
    // A choice's column is headed by its chip; "No value" by plain words.
    const name = column.color ? choiceChip({ name: column.name, color: column.color }) : element("span", { text: column.name })
    const heading = element("h2", { className: "board-column__name", id: headingId }, name, count)
    const now = () => this.column(column.id) // the column as it is when a control is used
    if (column.collapsed) {
      const expand = element("button", { type: "button", className: "button button--quiet", text: "Expand", "aria-label": `Expand ${column.name}`,
        onclick: () => this.saveView({ expand_columns: [ column.id ] }) })
      return element("section", { className: "board-column board-column--collapsed", "data-column": column.id, "data-collapsed": "true", "data-name": column.name, "aria-labelledby": headingId },
        heading, this.editable ? expand : null)
    }
    const head = element("header", { className: "board-column__head" }, heading)
    if (this.editable && column.id !== NO_VALUE) {
      head.classList.add("board-column__head--draggable")
      heading.addEventListener("dblclick", () => now() && this.startRenameColumn(now()))
      head.addEventListener("pointerdown", event => {
        if (event.target.closest("button, input, form") || this.renamingColumn) return
        const current = now()
        if (!current) return
        startDrag(event, {
          host: this, item: head.closest("[data-column]"),
          over: x => this.columnDropAt(x),
          drop: target => this.columnDropped(current, target),
          done: () => this.columnMarker?.remove()
        })
      })
    }
    if (this.editable) {
      head.append(element("button", { type: "button", className: "button button--quiet board-column__menu", text: "…", "aria-label": `Options for the column ${column.name}`,
        "aria-haspopup": "menu", onclick: event => now() && this.columnMenu(now(), event.currentTarget) }))
    }
    const list = element("ol", { className: "board-column__cards", "aria-labelledby": headingId }, ...this.listItems(column))
    const section = element("section", { className: "board-column", "data-column": column.id, "data-collapsed": "false", "data-name": column.name, "aria-labelledby": headingId }, head, list)
    if (this.editable) {
      section.append(element("button", { type: "button", className: "button button--quiet board-column__add", "aria-label": `Add a row to ${column.name}`, "data-sends": "",
        onclick: ({ currentTarget }) => now() && this.addTo(now(), currentTarget) }, "Add a row"))
    }
    return section
  }

  // A column's cards, then "Show more" while some are not loaded, then a
  // card just added whose place is further down (pinned).
  listItems(column) {
    const items = (column.rows || []).map(row => this.card(row, column))
    const pinned = this.pinnedIn(column)
    const unloaded = column.count - (column.rows?.length || 0) - (pinned ? 1 : 0)
    if (column.rows && unloaded > 0) {
      const section = this.sections.get(column.id)
      const more = section?.querySelector(".board-column__more") || element("li", { className: "board-column__more" },
        element("button", { type: "button", className: "button button--quiet", "data-more": column.id, onclick: () => this.column(column.id) && this.loadMore(this.column(column.id)) }))
      more.firstElementChild.textContent = `Show more (${unloaded})`
      items.push(more)
    }
    if (pinned) items.push(this.card(pinned, column))
    return items
  }

  // A row's card: the one already drawn while its row, column and note are
  // the same; otherwise built again.
  card(row, column) {
    const pinned = this.pinnedIn(column)?.id === row.id
    const signature = JSON.stringify([ row.title, row.values, row.files, column.id, pinned, this.view.card_fields, this.editable ])
    const drawn = this.cards.get(row.id)
    if (drawn?.signature === signature) return drawn.el
    const el = this.buildCard(row, column, pinned)
    this.cards.set(row.id, { el, signature })
    return el
  }

  buildCard(row, column, pinned) {
    const card = element("li", { className: "card", tabindex: "0", "data-row": row.id, "aria-label": row.title || "Untitled" }, ...this.cardBody(row))
    if (pinned) {
      card.classList.add("card--pinned")
      card.append(element("span", { className: "card__note label muted", text: "Just added. It takes its place in this view's order when you move on." }))
    }
    card.addEventListener("click", event => {
      if (event.target.closest("button")) return
      this.openRow(this.findRow(row.id) || row)
    })
    if (this.editable) {
      card.append(element("button", { type: "button", className: "button button--quiet card__menu", text: "…", "aria-label": `Options for ${row.title || "Untitled"}`,
        "aria-haspopup": "menu", tabindex: "-1", onclick: event => this.cardMenu(row, column, event.currentTarget) }))
      card.addEventListener("pointerdown", event => {
        if (event.target.closest("button")) return
        startDrag(event, { host: this, item: card, over: (x, y) => this.dropAt(x, y), drop: target => this.dropped(row, column, target), done: () => this.marker?.remove() })
      })
    }
    return card
  }

  cardElement(id) {
    return this.el.columns.querySelector(`[data-row="${id}"]`)
  }

  // More cards as a column scrolls to its end.
  observe() {
    this.observer?.disconnect()
    this.observer = new IntersectionObserver(entries => {
      entries.forEach(entry => {
        if (!entry.isIntersecting) return
        const column = this.column(entry.target.querySelector("[data-more]")?.dataset.more)
        if (column) this.loadMore(column)
      })
    })
    this.el.columns.querySelectorAll(".board-column__more").forEach(el => this.observer.observe(el))
  }

  // --- Menus ---

  columnMenu(column, anchor) {
    const items = []
    if (column.id !== NO_VALUE) {
      const visible = this.choiceColumns()
      const at = visible.findIndex(other => other.id === column.id)
      items.push({ label: "Rename column", action: () => this.startRenameColumn(column), keepFocus: true })
      if (at > 0) items.push({ label: "Move left", action: () => this.moveColumn(column, -1) })
      if (at >= 0 && at < visible.length - 1) items.push({ label: "Move right", action: () => this.moveColumn(column, 1) })
      items.push("-")
    }
    items.push(
      { label: "Collapse", action: () => this.saveView({ collapse_columns: [ column.id ] }) },
      { label: "Hide", action: () => this.saveView({ hide_columns: [ column.id ] }) }
    )
    openMenu({ anchor, label: `Column ${column.name}`, items })
  }

  // --- Column management (editors only) ---

  addColumnElement() {
    if (this.addColumnEl) return this.addColumnEl
    const wrap = element("div", { className: "board-add-column", "data-name": "Add a column" })
    const showTrigger = () => {
      const trigger = element("button", {
        type: "button", className: "button button--quiet board-add-column__trigger",
        text: "Add a column", onclick: () => showForm()
      })
      wrap.replaceChildren(trigger)
    }
    const showForm = () => {
      const input = element("input", {
        type: "text", className: "input board-add-column__input", name: "name",
        placeholder: "Column name", "aria-label": "New column name", maxlength: 100
      })
      const submit = element("button", { type: "submit", className: "button button--primary", text: "Add" })
      const cancel = element("button", {
        type: "button", className: "button button--quiet", text: "Cancel",
        onclick: () => { showTrigger(); wrap.querySelector("button")?.focus() }
      })
      const form = element("form", { className: "board-add-column__form" },
        input, element("div", { className: "board-add-column__actions" }, submit, cancel))
      form.addEventListener("keydown", event => {
        if (event.key === "Escape") {
          event.preventDefault()
          showTrigger()
          wrap.querySelector("button")?.focus()
        }
      })
      form.addEventListener("submit", async event => {
        event.preventDefault()
        const name = input.value.trim()
        if (!name) return input.focus()
        submit.disabled = true
        const ok = await this.addColumn(name)
        submit.disabled = false
        if (ok) showTrigger()
        else input.focus()
      })
      wrap.replaceChildren(form)
      input.focus()
    }
    showTrigger()
    this.addColumnEl = wrap
    return wrap
  }

  async addColumn(name) {
    const field = this.groupField
    if (!this.editable || !field) return false
    // The server answers the choice it already has by that name, ignoring capitals.
    const existing = (field.options?.choices || []).find(choice => choice.name.toLowerCase() === name.toLowerCase())
    if (existing) {
      this.say(`There is already a column called ${existing.name}.`)
      return false
    }
    this.startWrite()
    const answer = await send("POST", `/pages/${this.tableId}/fields/${field.id}/choices`, { name })
    if (!answer.ok) {
      this.say(`Column not added: ${answer.errors.join(" ")}`)
      this.endWrite()
      return false
    }
    // Someone else may have added it since this board read the field.
    const added = !(field.options?.choices || []).some(choice => choice.id === answer.data.choice.id)
    this.replaceField(answer.data.field)
    if (!added) {
      this.say(`There is already a column called ${answer.data.choice.name}.`)
      this.endWrite()
      await this.load()
      return false
    }
    this.say(`${answer.data.choice.name} is added.`)
    this.endWrite()
    await this.load()
    return true
  }

  startRenameColumn(column) {
    if (!this.editable || column.id === NO_VALUE) return
    const section = this.sections.get(column.id)
    const head = section?.querySelector(".board-column__head")
    if (!head) return
    this.renamingColumn = column.id
    const input = element("input", {
      type: "text", className: "input board-column__rename-input",
      value: column.name, "aria-label": "Column name", maxlength: 100
    })
    const save = element("button", { type: "submit", className: "button button--primary", text: "Save" })
    const cancel = element("button", {
      type: "button", className: "button button--quiet", text: "Cancel",
      onclick: () => this.cancelRenameColumn(column.id)
    })
    const form = element("form", { className: "board-column__rename" },
      input, element("div", { className: "board-column__rename-actions" }, save, cancel))
    form.addEventListener("keydown", event => {
      if (event.key === "Escape") {
        event.preventDefault()
        this.cancelRenameColumn(column.id)
      }
    })
    form.addEventListener("submit", async event => {
      event.preventDefault()
      const name = input.value.trim()
      if (!name) return input.focus()
      if (name === column.name) return this.cancelRenameColumn(column.id)
      save.disabled = true
      const ok = await this.renameColumn(column, name)
      save.disabled = false
      if (!ok) input.focus()
    })
    head.replaceChildren(form)
    input.focus()
    input.select()
  }

  cancelRenameColumn(id) {
    if (this.renamingColumn !== id) return
    this.renamingColumn = null
    this.sections.delete(id)
    this.draw()
    this.sections.get(id)?.querySelector(".board-column__menu")?.focus()
  }

  async renameColumn(column, name) {
    const field = this.groupField
    if (!this.editable || !field) return false
    const current = field.options?.choices || []
    const shown = current.map(choice => choice.id)
    const updated = current.map(choice => (choice.id === column.id
      ? { id: choice.id, name, color: choice.color }
      : { id: choice.id, name: choice.name, color: choice.color }))
    this.startWrite()
    const answer = await send("PATCH", `/pages/${this.tableId}/fields/${field.id}`, {
      field: { choices: updated, choices_shown: shown }
    })
    if (!answer.ok) {
      this.say(`Column not renamed: ${answer.errors.join(" ")}`)
      this.endWrite()
      return false
    }
    this.renamingColumn = null
    this.replaceField(answer.data.field)
    this.sections.delete(column.id)
    this.say(answer.data.notice || `Column renamed to ${name}.`)
    this.endWrite()
    await this.load()
    this.sections.get(column.id)?.querySelector(".board-column__menu")?.focus()
    return true
  }

  async moveColumn(column, delta) {
    const visible = this.choiceColumns()
    const at = visible.findIndex(other => other.id === column.id)
    const target = visible[at + delta]
    if (!target) return
    await this.reorderColumn(column.id, target.id, delta > 0 ? "after" : "before")
    this.sections.get(column.id)?.querySelector(".board-column__menu")?.focus()
  }

  columnDropAt(x) {
    const choiceSections = this.sectionsShown.filter(section => section.dataset.column !== NO_VALUE && !section.classList.contains("is-dragged"))
    if (choiceSections.length === 0) {
      this.columnMarker?.remove()
      return null
    }
    let index = choiceSections.findIndex(section => {
      const rect = section.getBoundingClientRect()
      return x < rect.left + rect.width / 2
    })
    if (index < 0) index = choiceSections.length
    this.columnMarker ||= element("div", { className: "board-column-drop", "aria-hidden": "true" })
    const before = choiceSections[index] || this.el.columns.querySelector(`[data-column="${NO_VALUE}"]`) || this.addColumnEl
    before ? this.el.columns.insertBefore(this.columnMarker, before) : this.el.columns.append(this.columnMarker)
    return { beforeId: choiceSections[index]?.dataset.column || null, afterId: choiceSections[index - 1]?.dataset.column || null }
  }

  columnDropped(column, target) {
    if (!target) return this.release()
    if (target.beforeId && target.beforeId !== column.id) return this.reorderColumn(column.id, target.beforeId, "before")
    if (target.afterId && target.afterId !== column.id) return this.reorderColumn(column.id, target.afterId, "after")
    this.release()
  }

  async reorderColumn(id, anchorId, side) {
    const field = this.groupField
    if (!this.editable || !field) return false
    const current = field.options?.choices || []
    const shown = current.map(choice => choice.id)
    const moving = current.find(choice => choice.id === id)
    if (!moving) return false
    const rest = current.filter(choice => choice.id !== id)
    const anchorIndex = rest.findIndex(choice => choice.id === anchorId)
    if (anchorIndex < 0) return false
    rest.splice(side === "after" ? anchorIndex + 1 : anchorIndex, 0, moving)
    const updated = rest.map(choice => ({ id: choice.id, name: choice.name, color: choice.color }))
    this.startWrite()
    const answer = await send("PATCH", `/pages/${this.tableId}/fields/${field.id}`, {
      field: { choices: updated, choices_shown: shown }
    })
    if (!answer.ok) {
      this.say(`Column not moved: ${answer.errors.join(" ")}`)
      this.endWrite()
      return false
    }
    this.replaceField(answer.data.field)
    this.say(`${moving.name} is moved.`)
    this.endWrite()
    await this.load()
    return true
  }

  replaceField(updated) {
    if (!updated) return
    this.fields = this.fields.map(field => (field.id === updated.id ? updated : field))
  }

  cardMenu(row, column, anchor) {
    column = this.column(column.id) || column
    row = column.rows?.find(other => other.id === row.id) || row
    const returnTo = this.cardElement(row.id) || anchor
    const items = [ { label: "Open row", action: () => this.openRow(row), keepFocus: true }, { label: "Open as a page", href: `/pages/${row.id}` } ]
    if (this.editable) {
      const others = this.columns.filter(other => other.id !== column.id)
      items.push("-", ...others.map(other => ({ label: `Move to ${other.name}`, action: () => this.moveCard(row, column, other, null) })))
      if (!this.sorted) {
        const at = column.rows.findIndex(other => other.id === row.id)
        if (at > 0) items.push({ label: "Move up", action: () => this.moveCard(row, column, column, at - 1) })
        if (at >= 0 && at < column.rows.length - 1) items.push({ label: "Move down", action: () => this.moveCard(row, column, column, at + 1) })
      }
    }
    openMenu({ anchor: returnTo, label: `Card ${row.title || "Untitled"}`, items, returnTo })
  }

  // --- Keys ---

  key(event) {
    const card = event.target.closest?.("[data-row]")
    if (!card || event.target !== card) return
    const id = Number(card.dataset.row)
    const columnEl = card.closest("[data-column]")
    const column = this.column(columnEl.dataset.column)
    const row = column.rows?.find(other => other.id === id) || this.findRow(id)
    const cards = [ ...columnEl.querySelectorAll("[data-row]") ]
    const at = cards.indexOf(card)
    const across = step => {
      const columns = [ ...this.el.columns.querySelectorAll("[data-column]") ]
      let index = columns.indexOf(columnEl) + step
      while (columns[index] && !columns[index].querySelector("[data-row]")) index += step
      const list = columns[index] && [ ...columns[index].querySelectorAll("[data-row]") ]
      list?.[Math.min(at, list.length - 1)]?.focus()
    }
    if (event.key === "ArrowDown") cards[at + 1]?.focus()
    else if (event.key === "ArrowUp") cards[at - 1]?.focus()
    else if (event.key === "ArrowRight") across(1)
    else if (event.key === "ArrowLeft") across(-1)
    else if (event.key === "Home") cards[0]?.focus()
    else if (event.key === "End") cards[cards.length - 1]?.focus()
    else if (event.key === "Enter" || event.key === " ") this.openRow(row)
    else if ((event.key === "F10" && event.shiftKey) || event.key === "ContextMenu") this.cardMenu(row, column, card)
    else return
    event.preventDefault()
  }

  // --- Moving ---

  // Where a dragged card would land: { column, index } (index among the
  // column's cards), with a marker there.
  dropAt(x, y) {
    const columnEl = document.elementFromPoint(x, y)?.closest("[data-column]")
    if (!columnEl || !this.el.columns.contains(columnEl)) {
      this.marker?.remove()
      return null
    }
    const column = this.column(columnEl.dataset.column)
    const list = columnEl.querySelector(".board-column__cards")
    if (!list) {
      this.marker?.remove()
      return { column, index: null }
    }
    const cards = [ ...list.querySelectorAll("[data-row]:not(.is-dragged):not(.card--pinned)") ]
    let index = cards.findIndex(card => {
      const rect = card.getBoundingClientRect()
      return y < rect.top + rect.height / 2
    })
    if (index < 0) index = cards.length
    this.marker ||= element("li", { className: "board-drop", "aria-hidden": "true" })
    const before = cards[index] || list.querySelector(".board-column__more")
    before ? list.insertBefore(this.marker, before) : list.append(this.marker)
    return { column, index: cards[index] ? column.rows.findIndex(row => row.id === Number(cards[index].dataset.row)) : column.rows.length }
  }

  dropped(row, from, { column, index }) {
    from = this.column(from.id) || from
    if (column.id === from.id) {
      if (this.sorted || index === null) return this.release()
      const at = from.rows.findIndex(other => other.id === row.id)
      if (index === at || index === at + 1) return this.release()
      return this.moveCard(row, from, column, index > at ? index - 1 : index)
    }
    this.moveCard(row, from, column, this.sorted ? null : index)
  }

  // Moves a card to column to at index (null: the top when sorted, else the
  // end), at once on screen; then through the write path: the field's value,
  // and the row's place when the view has no sort. Refused: back where it
  // was, with the server's sentence.
  async moveCard(row, from, to, index) {
    // The board may have been read again since the menu or drag began: act
    // on the columns and row as they are now.
    from = this.column(from.id)
    to = this.column(to.id)
    row = from?.rows?.find(other => other.id === row.id) || (from && this.pinnedIn(from)?.id === row.id ? this.pinnedIn(from) : null)
    if (!row || !to) return this.release()
    this.unpin()
    const before = { from: [ ...from.rows ], to: to.rows && [ ...to.rows ], fromCount: from.count, toCount: to.count }
    const at = from.rows.findIndex(other => other.id === row.id)
    if (at >= 0) from.rows.splice(at, 1)
    if (from !== to) {
      from.count -= 1
      to.count += 1
    }
    const list = to.rows || (to.rows = [])
    const place = index === null ? (this.sorted ? 0 : list.length) : Math.min(index, list.length)
    list.splice(place, 0, row)
    const key = this.groupKey
    const value = to.id === NO_VALUE ? null : to.id
    const old = row.values[key] ?? null
    row.values = { ...row.values, [key]: value }
    this.draw()
    this.cardElement(row.id)?.focus()

    // One write: the value and the place together, so a refusal leaves both
    // as they were. At the end of a column that is all loaded the row goes
    // last in the table, which is last in the column; with a sort, or below
    // the loaded part, its place is the view's to say.
    const next = list[place + 1]
    const where = !this.sorted && (next || list.length >= to.count) ? { before_id: next ? String(next.id) : "" } : null
    this.startWrite()
    let answer = { ok: true }
    if (from !== to) answer = await send("PATCH", `/pages/${row.id}/values`, { values: { [key]: value }, expected: { [key]: old }, ...where })
    else if (where) answer = await send("PATCH", `/pages/${row.id}/move`, where)
    if (!answer.ok) {
      from.rows = before.from
      to.rows = before.to
      from.count = before.fromCount
      to.count = before.toCount
      row.values = { ...row.values, [key]: old }
      this.draw()
      this.cardElement(row.id)?.focus()
      this.say(`Not moved: ${answer.errors.join(" ")}`)
    } else {
      this.say(from === to ? `${row.title || "Untitled"} is moved.` : `${row.title || "Untitled"} is moved to ${to.name}.`)
    }
    this.endWrite()
  }

  // "Add a row" at a column's foot: a row with that choice, opened beside
  // the board to name it.
  // Its place in the view's order may be further down the column than is
  // loaded, so it is pinned at the foot of the loaded part (keepPinned).
  // Closing the row's panel brings focus back to its card.
  async addTo(column, button) {
    this.unpin()
    const whole = !this.sorted && (column.rows?.length || 0) >= column.count
    this.startWrite()
    const row = await this.addRow(column.id === NO_VALUE ? {} : { [this.groupKey]: column.id }, button)
    if (row) {
      if (whole) column.rows = [ ...(column.rows || []), row ]
      else this.pinned = { row, column: column.id }
      column.count += 1
      this.draw()
      this.openRow(row)
      this.returnFocus = null
    }
    this.endWrite()
  }
}
