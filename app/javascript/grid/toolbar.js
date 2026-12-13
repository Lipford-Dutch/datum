import { openPanel, element, select } from "grid/menu"
import { sortChanges, filterChanges } from "grid/view_settings"

// The controls above the grid: which fields show, filters (each from its
// field's declared operators, joined by "and"), sorts on several levels and
// grouping by one field. Filters and sorts apply privately for the current
// member (viewers included) until an editor chooses "Save for everyone" or
// anyone clicks "Reset". Other view settings save directly (editors only).
const OPERATORS = {
  contains: "contains", does_not_contain: "does not contain", is: "is", is_not: "is not",
  is_empty: "is empty", is_not_empty: "is not empty", is_error: "is an error", "=": "=", "!=": "≠", "<": "<", "<=": "≤", ">": ">", ">=": "≥",
  is_any_of: "is any of", is_none_of: "is none of", has_any_of: "has any of", has_all_of: "has all of", has_none_of: "has none of"
}
const NO_VALUE = [ "is_empty", "is_not_empty", "is_error" ]
const MANY = [ "is_any_of", "is_none_of", "has_any_of", "has_all_of", "has_none_of" ]

export class Toolbar {
  constructor(element, grid) {
    this.element = element
    this.grid = grid
  }

  get view() { return this.grid.view }
  get fields() { return this.grid.fields }

  field(key) {
    return this.fields.find(field => field.key === key)
  }

  render() {
    const { view } = this
    const filters = view.filters.length
    const sorts = view.sorts.length
    const group = view.group_by && this.field(view.group_by.field)?.name
    const hidden = view.hidden_fields.length
    const button = (text, open, active) => element("button", {
      type: "button", className: `button grid-toolbar__button${active ? " grid-toolbar__button--on" : ""}`,
      "aria-haspopup": "dialog", text, onclick: event => open(event.currentTarget)
    })
    this.filterButton = button(filters ? `Filter: ${filters}` : "Filter", anchor => this.openFilters(anchor), filters)
    this.sortButton = button(sorts ? `Sort: ${sorts}` : "Sort", anchor => this.openSorts(anchor), sorts)
    if (!this.grid.editable) {
      const said = [
        group && `grouped by ${group}`,
        hidden && `${hidden === 1 ? "1 field" : `${hidden} fields`} hidden`
      ].filter(Boolean)
      this.element.replaceChildren(...[
        this.filterButton,
        this.sortButton,
        this.grid.hasPrivateChanges ? this.privateBar() : null,
        said.length ? element("p", { className: "muted label", text: `This view: ${said.join(" · ")}.` }) : null
      ].filter(Boolean))
      return
    }
    // On a phone (the list of rows, M14) which fields show is the view's
    // layout, left to a larger screen; filters, sorts and grouping stay.
    this.element.replaceChildren(...[
      this.phone ? null : button(hidden ? `Fields: ${hidden} hidden` : "Fields", anchor => this.openFields(anchor), hidden),
      this.filterButton,
      this.sortButton,
      button(group ? `Group: ${group}` : "Group", anchor => this.openGroup(anchor), group),
      this.grid.hasPrivateChanges ? this.privateBar() : null
    ].filter(Boolean))
  }

  privateBar() {
    const bar = element("div", { className: "grid-toolbar__private", role: "group", "aria-label": "Private view changes" })
    bar.append(element("span", { className: "label muted grid-toolbar__private-label", text: "Only for you" }))
    if (this.grid.editable) {
      bar.append(element("button", {
        type: "button", className: "button button--primary", text: "Save for everyone",
        onclick: () => this.grid.savePrivate()
      }))
    }
    bar.append(element("button", {
      type: "button", className: "button button--quiet", text: "Reset",
      onclick: () => this.grid.resetPrivate()
    }))
    return bar
  }

  applyPrivate(patch, status) {
    this.grid.applyPrivate(patch)
    status.textContent = this.grid.hasPrivateChanges ? "Only for you." : "Matches the shared view."
    this.render()
  }

  async save(patch, status) {
    status.textContent = "Saving…"
    const answer = await this.grid.saveView(patch)
    status.textContent = answer.ok ? "Saved." : `Not saved: ${answer.errors.join(" ")}`
    this.render()
    return answer.ok
  }

  // A change draws the toolbar's buttons again: closing a panel goes back to
  // the one that opened it, as it is now.
  opener(anchor) {
    const at = [ ...this.element.children ].indexOf(anchor)
    return () => (anchor.isConnected ? anchor : this.element.children[at])
  }

  status() {
    return element("p", { className: "hint", role: "status" })
  }

  // Which fields show. The primary field always does.
  openFields(anchor) {
    openPanel({ anchor, title: "Fields in this view", returnTo: this.opener(anchor), build: body => {
      const status = this.status()
      const list = element("ul", { className: "popup__list" })
      this.fields.filter(field => !field.primary).forEach(field => {
        const box = element("input", { type: "checkbox", id: `grid-show-${field.key}` })
        box.checked = !this.view.hidden_fields.includes(field.key)
        box.addEventListener("change", () => {
          this.save(box.checked ? { show: [ field.key ] } : { hide: [ field.key ] }, status)
        })
        list.append(element("li", { className: "field--check" }, box, element("label", { for: box.id, text: field.name })))
      })
      body.append(list, status)
    } })
  }

  // added: a filter to start with (the header's "Filter by this field").
  openFilters(anchor, added) {
    openPanel({ anchor, title: "Filters", returnTo: this.opener(anchor), build: body => {
      this.drafts = this.view.filters.map(filter => ({ ...filter }))
      if (added) this.drafts.push(added)
      const rows = element("div", { className: "popup__rows" })
      const status = this.status()
      const save = () => {
        const complete = this.drafts.filter(filter => this.complete(filter))
        if (complete.length < this.drafts.length) status.textContent = "Choose a value for each filter to use it."
        const changes = filterChanges(this.view.filters, complete)
        if (changes.remove_filters.length || changes.add_filters.length) this.applyPrivate(changes, status)
      }
      // focus: [ a filter's place, its control's label ], for the keyboard to stay where it was.
      const draw = focus => {
        rows.replaceChildren(...this.drafts.map((filter, index) => this.filterRow(filter, index, draw, save)))
        if (this.drafts.length === 0) rows.append(element("p", { className: "muted", text: "No filters: every row shows." }))
        if (focus) (rows.children[focus[0]]?.querySelector(`[aria-label="${focus[1]}"]`) || add).focus()
      }
      const add = element("button", { type: "button", className: "button", text: "Add a filter", onclick: () => {
        const field = this.fields[0]
        this.drafts.push({ field: field.key, op: field.operators[0] })
        draw()
        rows.lastElementChild?.querySelector("select")?.focus()
      } })
      draw()
      body.append(rows, add, status)
      if (added) save()
    } })
  }

  complete(filter) {
    if (NO_VALUE.includes(filter.op)) return true
    const value = filter.value
    return Array.isArray(value) ? value.length > 0 : value !== undefined && value !== null && String(value).trim() !== ""
  }

  filterRow(filter, index, draw, save) {
    const field = this.field(filter.field) || this.fields[0]
    const fieldSelect = select("Field", this.fields.map(f => [ f.name, f.key ]), field.key)
    fieldSelect.addEventListener("change", () => {
      const next = this.field(fieldSelect.value)
      this.drafts[index] = { field: next.key, op: next.operators[0] }
      draw([ index, "Field" ])
      save()
    })
    const opSelect = select("Operator", field.operators.map(op => [ OPERATORS[op] || op, op ]), filter.op)
    opSelect.addEventListener("change", () => {
      const many = MANY.includes(opSelect.value)
      this.drafts[index] = { field: field.key, op: opSelect.value, ...(NO_VALUE.includes(opSelect.value) ? {} : { value: many ? [] : "" }) }
      draw([ index, "Operator" ])
      save()
    })
    const remove = element("button", { type: "button", className: "button button--quiet", text: "Remove", "aria-label": `Remove the filter on ${field.name}`, onclick: () => {
      this.drafts.splice(index, 1)
      draw([ Math.min(index, this.drafts.length - 1), "Field" ])
      save()
    } })
    const value = NO_VALUE.includes(filter.op) ? null : this.valueInput(field, filter, value => {
      this.drafts[index] = { ...this.drafts[index], value }
      save()
    })
    return element("div", { className: "popup__row" }, element("span", { className: "label muted", text: index === 0 ? "Where" : "and" }), fieldSelect, opSelect, value, remove)
  }

  // The value input that suits the field and operator.
  valueInput(field, filter, changed) {
    const many = MANY.includes(filter.op)
    const listed = this.listedOptions(field)
    let input
    if (listed) {
      input = select("Value", many ? listed : [ [ "Choose…", "" ], ...listed ], filter.value, many ? { multiple: true, size: Math.min(5, listed.length) } : {})
      input.addEventListener("change", () => {
        const chosen = [ ...input.selectedOptions ].map(option => option.value)
        changed(many ? chosen : chosen[0] || "")
      })
    } else {
      // A formula giving a date filters like a date field (M6).
      const type = [ "date", "created_time", "updated_time" ].includes(field.type) || [ "date", "datetime" ].includes(field.options?.result_type) ? "date" : "text"
      // No decimal keypad for numbers (M14): iOS's has no minus key.
      input = element("input", { className: "input", type, "aria-label": "Value" })
      input.value = filter.value ?? ""
      let timer
      input.addEventListener("input", () => {
        clearTimeout(timer)
        timer = setTimeout(() => changed(input.value), 400)
      })
    }
    return input
  }

  // [label, value] for fields whose values are a list to pick from.
  listedOptions(field) {
    if (field.type === "checkbox") return [ [ "Ticked", "true" ], [ "Not ticked", "false" ] ]
    if (field.options?.result_type === "boolean") return [ [ "TRUE", "true" ], [ "FALSE", "false" ] ] // M6: a formula giving TRUE or FALSE
    if (field.type === "person") return [ ...this.grid.members.values() ].map(member => [ member.name, String(member.id) ])
    if (field.options?.choices) return field.options.choices.map(choice => [ choice.name, choice.id ])
    return null
  }

  openSorts(anchor) {
    openPanel({ anchor, title: "Sorts", returnTo: this.opener(anchor), build: body => {
      const sortable = this.fields.filter(field => field.sortable)
      let sorts = this.view.sorts.map(sort => ({ direction: "asc", ...sort }))
      const rows = element("div", { className: "popup__rows" })
      const status = this.status()
      const save = () => this.applyPrivate(sortChanges(this.view.sorts, sorts), status)
      const draw = () => {
        rows.replaceChildren(...sorts.map((sort, index) => {
          const field = select("Field", sortable.map(f => [ f.name, f.key ]), sort.field)
          field.addEventListener("change", () => { sorts[index].field = field.value; save() })
          const direction = select("Direction", [ [ "Ascending", "asc" ], [ "Descending", "desc" ] ], sort.direction)
          direction.addEventListener("change", () => { sorts[index].direction = direction.value; save() })
          const remove = element("button", { type: "button", className: "button button--quiet", text: "Remove", "aria-label": `Remove the sort on ${this.field(sort.field)?.name}`, onclick: () => {
            sorts = sorts.filter((_, k) => k !== index)
            draw()
            ;(rows.children[Math.min(index, sorts.length - 1)]?.querySelector("select") || add).focus()
            save()
          } })
          return element("div", { className: "popup__row" }, element("span", { className: "label muted", text: index === 0 ? "Sort by" : "then by" }), field, direction, remove)
        }))
        if (sorts.length === 0) rows.append(element("p", { className: "muted", text: "No sorts: rows keep the table's order." }))
      }
      const add = element("button", { type: "button", className: "button", text: "Add a sort", onclick: () => {
        if (sorts.length >= 5) return
        const unused = sortable.find(field => !sorts.some(sort => sort.field === field.key)) || sortable[0]
        sorts.push({ field: unused.key, direction: "asc" })
        draw()
        save()
      } })
      draw()
      body.append(rows, add, status)
    } })
  }

  openGroup(anchor) {
    openPanel({ anchor, title: "Group", returnTo: this.opener(anchor), build: body => {
      const status = this.status()
      const group = this.view.group_by || {}
      const field = select("Group by", [ [ "Not grouped", "" ], ...this.fields.filter(f => f.sortable).map(f => [ f.name, f.key ]) ], group.field)
      const direction = select("Group order", [ [ "Ascending", "asc" ], [ "Descending", "desc" ] ], group.direction || "asc")
      const save = () => this.save({ group_by: field.value ? { field: field.value, direction: direction.value } : null }, status)
      field.addEventListener("change", save)
      direction.addEventListener("change", save)
      body.append(element("div", { className: "popup__row" }, element("span", { className: "label muted", text: "Group by" }), field, direction), status)
    } })
  }
}
