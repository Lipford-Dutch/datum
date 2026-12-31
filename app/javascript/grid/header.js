import { cellFor } from "grid/cells"
import { MIN_WIDTH, MAX_WIDTH } from "grid/columns"
import { openMenu, openPanel, element, select, reposition } from "grid/menu"
import { send } from "grid/api"
import { sentBy } from "sends"
import { confirm } from "confirm"
import { fieldOptions, formulaOptions } from "grid/field_options"

// M12: the warning that the rules naming a field will switch off.
const rulesSwitchedOff = (rules) =>
  `The ${rules.length === 1 ? "rule" : "rules"} ${rules.join(", ")} ${rules.length === 1 ? "uses" : "use"} it and will be switched off.`

// The header row, mixed into Grid: each field's name and type icon, a menu
// for what can be done with the field (editors only), "+" to add a field,
// and dragging a header to reorder or its edge to resize. Hiding, order,
// widths and frozen fields change the view for this member only until saved
// for everyone (#102); names, types and deleting go through the field endpoints.
export default {
  // Builds the header again when what it shows changed.
  renderHead() {
    const row = this.headRow
    const { list, frozen } = this.columns
    const [ from, to ] = this.window
    const layout = JSON.stringify([ list.map(c => [ c.field.key, c.field.name, c.field.type, c.width ]), frozen, from, to, this.view.sorts ])
    if (row.dataset.layout === layout) return
    row.dataset.layout = layout
    const focused = row.contains(document.activeElement)
    row.replaceChildren()
    row.style.width = `${this.columns.width + (this.editable ? 44 : 0)}px`
    this.viewport.setAttribute("aria-colcount", String(list.length + (this.editable ? 1 : 0)))
    for (let c = 0; c < frozen; c++) row.append(this.headCell(c))
    if (from > frozen) row.append(this.spacer(list[from].left - this.columns.frozenWidth))
    for (let c = from; c < to; c++) row.append(this.headCell(c))
    if (to < list.length) row.append(this.spacer(this.columns.width - (list[to - 1]?.left ?? 0) - (list[to - 1]?.width ?? 0)))
    if (this.editable) {
      const add = element("div", { className: "grid-head__cell grid-head__add", role: "columnheader", "aria-colindex": list.length + 1, "data-c": list.length, tabindex: -1, "aria-label": "Add a field", title: "Add a field" })
      add.append(this.icon("plus"))
      row.append(add)
    }
    if (this.display) this.paintSelection()
    if (focused) this.focus()
  },

  headCell(c) {
    const column = this.columns.list[c]
    const field = column.field
    const sort = this.view.sorts.find(s => s.field === field.key)
    const cell = element("div", {
      className: `grid-head__cell grid-cell--${cellFor(field).align}${c < this.columns.frozen ? " grid-cell--frozen" : ""}${c === this.columns.frozen - 1 ? " grid-cell--frozen-last" : ""}`,
      role: "columnheader", "aria-colindex": c + 1, "data-c": c, tabindex: -1,
      "aria-sort": sort ? (sort.direction === "desc" ? "descending" : "ascending") : null,
      "aria-haspopup": this.editable ? "menu" : null
    })
    cell.style.width = `${column.width}px`
    if (c < this.columns.frozen) cell.style.left = `${column.left}px`
    const icon = this.icon(this.types[field.type]?.icon || "type")
    icon.classList.add("grid-head__icon")
    if (field.computed) icon.classList.add("grid-head__icon--computed") // M6: computed looks computed
    const name = element("span", { className: "grid-head__name", text: field.name })
    cell.append(icon, name)
    if (this.editable) cell.append(element("span", { className: "grid-head__edge", "data-edge": c, "aria-hidden": "true" }))
    return cell
  },

  headerKey(event) {
    const c = this.active.c
    if (event.key === "ArrowDown") return
    if ([ "Enter", " ", "F2", "ContextMenu" ].includes(event.key) || (event.key === "F10" && event.shiftKey)) {
      event.preventDefault()
      if (c === this.columns.list.length) this.addFieldPanel(this.activeCell())
      else this.headerMenu(c)
    }
  },

  // Pointer on the header: the edge resizes; a drag reorders; a click opens the menu.
  headerPointer(event) {
    const cell = event.target.closest("[data-c]")
    if (!cell) return
    const c = Number(cell.dataset.c)
    event.preventDefault()
    if (c === this.columns.list.length) return this.addFieldPanel(cell)
    if (event.target.closest("[data-edge]")) return this.resizeFrom(event, c)

    const startX = event.clientX
    let dragging = false, target = c
    const marker = element("div", { className: "grid-drop grid-drop--column" })
    const move = over => {
      if (!this.editable || c === 0) return
      if (!dragging && Math.abs(over.clientX - startX) < 5) return
      dragging = true
      const x = over.clientX - this.viewport.getBoundingClientRect().left + this.viewport.scrollLeft
      target = this.columns.list.findIndex(column => x < column.left + column.width / 2)
      if (target < 0) target = this.columns.list.length
      target = Math.max(1, target)
      const edge = target < this.columns.list.length ? this.columns.list[target].left : this.columns.width
      marker.style.left = `${edge}px`
      marker.style.height = `${this.viewport.scrollHeight}px`
      if (!marker.isConnected) this.layer.append(marker)
    }
    const up = () => {
      document.removeEventListener("pointermove", move)
      document.removeEventListener("pointerup", up)
      marker.remove()
      this.moveTo(-1, c)
      if (dragging) this.moveField(c, target)
      else if (this.editable) this.headerMenu(c)
    }
    document.addEventListener("pointermove", move)
    document.addEventListener("pointerup", up)
  },

  resizeFrom(event, c) {
    const column = this.columns.list[c]
    const startX = event.clientX
    let width = column.width
    const move = over => {
      width = Math.max(MIN_WIDTH, Math.min(MAX_WIDTH, column.width + over.clientX - startX))
      this.view = { ...this.view, field_widths: { ...this.view.field_widths, [column.field.key]: width } }
      this.reshape()
    }
    const up = () => {
      document.removeEventListener("pointermove", move)
      document.removeEventListener("pointerup", up)
      if (width !== column.width) this.applyPrivate({ field_widths: { [column.field.key]: width } })
    }
    document.addEventListener("pointermove", move)
    document.addEventListener("pointerup", up)
  },

  // Moves the field at c to just before the field at target (past the
  // last: to the end), saved as that one move.
  moveField(c, target) {
    if (c === 0 || target === c || target === c + 1) return
    const key = this.columns.list[c].field.key
    const before = this.columns.list[target]?.field.key ?? null
    this.applyPrivate({ move_field: { field: key, before } })
    this.active = { r: -1, c: this.columns.list.findIndex(column => column.field.key === key) }
  },

  resizeBy(c, step) {
    const column = this.columns.list[c]
    const width = Math.max(MIN_WIDTH, Math.min(MAX_WIDTH, column.width + step))
    this.applyPrivate({ field_widths: { [column.field.key]: width } })
  },

  headerMenu(c, point) {
    if (!this.editable) return
    const column = this.columns.list[c]
    if (!column) return
    const field = column.field
    const anchor = this.headRow.querySelector(`[data-c="${c}"]`) || this.viewport
    // Sorting from the header puts this field's sort first, privately until saved for everyone.
    const sortBy = direction => this.applyPrivate({ add_sorts: [ { field: field.key, direction, first: true } ] })
    const items = [
      { label: "Edit field…", action: () => this.editFieldPanel(field, anchor) },
      { label: "Rename…", action: () => this.renamePanel(field, anchor) },
      field.type === "formula" && { label: "Edit formula…", action: () => this.formulaPanel(field, anchor) },
      !field.primary && !field.computed && field.type !== "link" && { label: "Change type…", action: () => this.retypePanel(field, anchor) },
      !field.primary && { label: "Hide", action: () => this.applyPrivate({ hide: [ field.key ] }) },
      "-",
      field.sortable && { label: "Sort ascending", action: () => sortBy("asc") },
      field.sortable && { label: "Sort descending", action: () => sortBy("desc") },
      field.operators.length > 0 && { label: "Filter by this field…", action: () => this.filterBy(field) },
      { label: c < this.columns.frozen && c > 0 ? "Unfreeze" : "Freeze up to here", action: () => this.applyPrivate({ frozen_fields: c < this.columns.frozen && c > 0 ? c : Math.min(c + 1, 10) }) },
      "-",
      c > 1 && { label: "Move left", action: () => this.moveField(c, c - 1) },
      c > 0 && c < this.columns.list.length - 1 && { label: "Move right", action: () => this.moveField(c, c + 2) },
      { label: "Wider", action: () => this.resizeBy(c, 40) },
      { label: "Narrower", action: () => this.resizeBy(c, -40) },
      !field.primary && "-",
      !field.primary && { label: "Delete field…", danger: true, action: () => this.deleteField(field) }
    ].filter(Boolean)
    openMenu({ anchor, point, label: `${field.name} field`, items, returnTo: anchor })
  },

  filterBy(field) {
    const op = field.operators.includes("is_not_empty") ? "is_not_empty" : field.operators[0]
    this.toolbar.openFilters(this.toolbar.filterButton || this.viewport, { field: field.key, op })
  },

  renamePanel(field, anchor) {
    openPanel({ anchor, title: `Rename ${field.name}`, returnTo: anchor, build: (body, popup) => {
      const input = element("input", { className: "input", "aria-label": "Field name", maxlength: 100, value: field.name })
      const status = element("p", { className: "hint", role: "status" })
      const form = element("form", { className: "popup__form", onsubmit: async event => {
        event.preventDefault()
        const answer = await send("PATCH", `/pages/${this.tableId}/fields/${field.id}`, { field: { name: input.value } })
        if (!answer.ok) return (status.textContent = answer.errors.join(" "))
        popup.close()
        this.reloadShape()
      } }, input, element("button", { type: "submit", className: "button button--primary", text: "Rename" }), status)
      body.append(form)
      setTimeout(() => input.select())
    } })
  },

  // Change type: choose, see how many values will not convert, then confirm.
  retypePanel(field, anchor) {
    openPanel({ anchor, title: `Change the type of ${field.name}`, returnTo: anchor, build: (body, popup) => {
      const types = Object.entries(this.types).filter(([ type ]) => type !== field.type).map(([ type, about ]) => [ about.label, type ])
      const choose = select("New type", types, null)
      const status = element("p", { className: "hint", role: "status" })
      const confirm = element("button", { type: "button", className: "button button--primary", text: "Change type", disabled: true })
      const check = async () => {
        confirm.disabled = true
        status.textContent = "Checking…"
        const answer = await this.read(`/pages/${this.tableId}/fields/${field.id}/retype/edit.json?type=${encodeURIComponent(choose.value)}`)
        if (!answer.ok) return (status.textContent = answer.errors.join(" "))
        const { with_value: withValue, will_not_convert: lost, readers = [], rules = [] } = answer.data
        status.textContent = (withValue === 0 ? "No row has a value yet, so nothing is lost."
          : lost === 0 ? `All ${withValue} values will convert.`
            : `${lost} of ${withValue} values will not convert and will be blank. The change log keeps the old values.`) +
          (readers.length ? ` ${readers.join(", ")} ${readers.length === 1 ? "reads" : "read"} it and will be worked out again.` : "") +
          (rules.length && choose.value !== field.type ? ` ${rulesSwitchedOff(rules)}` : "")
        confirm.disabled = false
      }
      choose.addEventListener("change", check)
      confirm.addEventListener("click", async () => {
        const answer = await send("PATCH", `/pages/${this.tableId}/fields/${field.id}/retype`, { type: choose.value })
        if (!answer.ok) return (status.textContent = answer.errors.join(" "))
        popup.close()
        this.reloadShape()
      })
      body.append(element("div", { className: "popup__form" }, choose, confirm), status)
      check()
    } })
  },

  // Says first what goes with it: a link's partner, and the fields that
  // read it, which will show an error naming it (M6).
  async deleteField(field) {
    const about = await this.read(`/pages/${this.tableId}/fields/${field.id}/edit.json`)
    if (this.closed) return // the question would open on the page the member went to
    const notes = []
    if (about.ok && about.data.partner) notes.push(`This also deletes ${about.data.partner.name}, its partner in ${about.data.partner.table}.`)
    if (about.ok && about.data.readers?.length) notes.push(`${about.data.readers.join(", ")} ${about.data.readers.length === 1 ? "reads" : "read"} it and will show an error.`)
    if (about.ok && about.data.rules?.length) notes.push(rulesSwitchedOff(about.data.rules)) // M12
    if (!await confirm([ `Delete ${field.name} and its value in every row?`, ...notes, "The change log keeps the old values." ].join(" "), { action: "Delete field" })) return
    const answer = await send("DELETE", `/pages/${this.tableId}/fields/${field.id}`)
    if (!answer.ok) return this.say(answer.errors.join(" "))
    this.say(`${field.name} is deleted.`)
    this.reloadShape()
  },

  addFieldPanel(anchor) {
    if (!this.editable) return
    openPanel({ anchor, title: "Add a field", returnTo: anchor, build: (body, popup) => {
      const name = element("input", { className: "input", "aria-label": "Name", placeholder: "Name", maxlength: 100, required: true })
      const type = select("Type", Object.entries(this.types).map(([ key, about ]) => [ about.label, key ]), "text")
      const status = element("p", { className: "hint", role: "status" })
      // What the type needs: a select's choices, a link's table (M6).
      const more = element("div", { className: "popup__more" })
      let extra = { options: () => ({}) }
      type.addEventListener("change", async () => {
        extra = await fieldOptions(more, { tableId: this.tableId, type: type.value, name: () => name.value, left: () => this.closed })
        reposition(popup.element, anchor)
      })
      const form = element("form", { className: "popup__form popup__form--stacked", onsubmit: async event => {
        event.preventDefault()
        const options = extra.options()
        if (options === null) return (status.textContent = "Choose what this field reads first.")
        const answer = await sentBy(event.submitter, send("POST", `/pages/${this.tableId}/fields`, { field: { name: name.value, type: type.value, options } }))
        if (!answer.ok) return (status.textContent = answer.errors.join(" "))
        popup.close({ refocus: false })
        await this.reloadShape()
        this.moveTo(-1, this.columns.list.findIndex(column => column.field.key === answer.data.field.key))
        answer.data.tasks?.forEach(task => this.watchTask(task))
      } }, name, type, more, element("button", { type: "submit", className: "button button--primary", "data-sends": "", text: "Add field" }), status)
      body.append(form)
    } })
  },

  // A field's name and everything its type can be set to, in one panel.
  async editFieldPanel(field, anchor) {
    const about = await this.read(`/pages/${this.tableId}/fields/${field.id}/edit.json`)
    if (this.closed) return
    if (!about.ok) return this.say(about.errors.join(" "))
    const now = about.data.field
    const more = element("div", { className: "popup__more" })
    const name = element("input", { className: "input", "aria-label": "Name", maxlength: 100, required: true, value: now.name })
    const extra = await fieldOptions(more, { tableId: this.tableId, type: now.type, name: () => name.value, field: now, formula: about.data.formula || "", left: () => this.closed })
    if (this.closed) return
    openPanel({ anchor: anchor.isConnected ? anchor : this.viewport, title: `Edit ${now.name}`, returnTo: anchor, build: (body, popup) => {
      const status = element("p", { className: "hint", role: "status" })
      const before = JSON.stringify(extra.options())
      const form = element("form", { className: "popup__form popup__form--stacked", onsubmit: async event => {
        event.preventDefault()
        const change = { name: name.value }
        const options = extra.options()
        if (extra.choices) Object.assign(change, { choices: extra.choices(), choices_shown: (now.options.choices || []).map(choice => choice.id) })
        else if (options && JSON.stringify(options) !== before) change.options = options
        status.textContent = "Saving…"
        const answer = await send("PATCH", `/pages/${this.tableId}/fields/${field.id}`, { field: change })
        if (!answer.ok) return (status.textContent = answer.errors.join(" "))
        popup.close()
        await this.reloadShape()
        answer.data.tasks?.forEach(task => this.watchTask(task))
      } }, name, more, element("button", { type: "submit", className: "button button--primary", text: "Save field" }), status)
      body.append(element("p", { className: "label muted", text: this.types[now.type]?.label || "" }), form)
      setTimeout(() => name.select())
    } })
  },

  // A formula field's formula, in the formula editor (M6). Saving it works
  // the table out again; a big table does it in a task the footer shows.
  async formulaPanel(field, anchor) {
    const about = await this.read(`/pages/${this.tableId}/fields/${field.id}/edit.json`)
    if (this.closed) return
    if (!about.ok) return this.say(about.errors.join(" "))
    openPanel({ anchor, title: `Formula of ${field.name}`, returnTo: anchor, build: (body, popup) => {
      const more = element("div", { className: "popup__more" })
      const extra = formulaOptions(more, { tableId: this.tableId, fieldId: field.id, name: () => field.name, text: about.data.formula || "", options: field.options, left: () => this.closed })
      const status = element("p", { className: "hint", role: "status" })
      const form = element("form", { className: "popup__form popup__form--stacked", onsubmit: async event => {
        event.preventDefault()
        const answer = await send("PATCH", `/pages/${this.tableId}/fields/${field.id}`, { field: { options: extra.options() } })
        if (!answer.ok) return (status.textContent = answer.errors.join(" "))
        popup.close()
        await this.reloadShape()
        answer.data.tasks?.forEach(task => this.watchTask(task))
      } }, more, element("button", { type: "submit", className: "button button--primary", text: "Save formula" }), status)
      body.append(form)
      setTimeout(() => extra.editor.input.focus())
    } })
  }
}
