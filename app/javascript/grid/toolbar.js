import { openPanel, element, select } from "grid/menu"
import { sortChanges, filterChanges, conditionsOf, filterShape, filtersFor } from "grid/view_settings"
import { findBar } from "grid/find"

// The controls above the grid: which fields show, filters (each from its
// field's declared operators, joined by "and", or by "or" when the member
// chooses to match any), sorts on several levels, grouping by one field and
// the row height. Every change applies only for the current member (viewers
// included: #77, #102) until an editor chooses "Save for everyone" or anyone
// clicks "Reset"; the bar says which parts are theirs, and the Filter and
// Sort panels mark each line that is.
const OPERATORS = {
  contains: "contains", does_not_contain: "does not contain", is: "is", is_not: "is not",
  is_empty: "is empty", is_not_empty: "is not empty", is_error: "is an error", "=": "=", "!=": "≠", "<": "<", "<=": "≤", ">": ">", ">=": "≥",
  is_any_of: "is any of", is_none_of: "is none of", has_any_of: "has any of", has_all_of: "has all of", has_none_of: "has none of",
  within: "is"
}
const NO_VALUE = [ "is_empty", "is_not_empty", "is_error" ]
const MANY = [ "is_any_of", "is_none_of", "has_any_of", "has_all_of", "has_none_of" ]
// #77: the relative dates "within" takes, counted from today on the workspace's clock.
const RELATIVE_DATES = [
  [ "Today", "today" ], [ "Yesterday", "yesterday" ], [ "Tomorrow", "tomorrow" ], [ "This week", "this_week" ],
  [ "In the past 7 days", "past_7_days" ], [ "In the next 7 days", "next_7_days" ], [ "This month", "this_month" ],
  [ "Before today (overdue)", "overdue" ]
]
const MATCHES = [ [ "all of these filters", "all" ], [ "any of these filters", "any" ] ]
const ROW_HEIGHT_OPTIONS = [
  [ "compact", "Compact", "1 line" ],
  [ "medium", "Medium", "2 lines" ],
  [ "tall", "Tall", "4 lines" ]
]
let pickers = 0

// A filter or sort as compared with the view's saved ones.
const conditionKey = filter => JSON.stringify(Array.isArray(filter?.any) ? { any: filter.any.map(conditionKey) } : [ filter?.field, filter?.op, filter?.value ])
const sortKey = sort => JSON.stringify([ sort?.field, sort?.direction || "asc" ])
const capitalized = text => `${text[0].toUpperCase()}${text.slice(1)}`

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
    const filters = conditionsOf(view.filters).length
    const sorts = view.sorts.length
    const group = view.group_by && this.field(view.group_by.field)?.name
    const hidden = view.hidden_fields.length
    const button = (text, open, active) => element("button", {
      type: "button", className: `button grid-toolbar__button${active ? " grid-toolbar__button--on" : ""}`,
      "aria-haspopup": "dialog", text, onclick: event => open(event.currentTarget)
    })
    this.filterButton = button(filters ? `Filter: ${filters}` : "Filter", anchor => this.openFilters(anchor), filters)
    this.sortButton = button(sorts ? `Sort: ${sorts}` : "Sort", anchor => this.openSorts(anchor), sorts)
    const heightName = this.grid.rowHeightName || "compact"
    const heightLabel = heightName === "compact" ? "Row height" : `Row height: ${capitalized(heightName)}`
    this.heightButton = this.phone ? null : button(heightLabel, anchor => this.openRowHeight(anchor), heightName !== "compact")
    const findControl = this.phone ? null : this.findControl()
    // On a phone (the list of rows, M14) which fields show is the view's
    // layout, left to a larger screen; filters, sorts and grouping stay.
    this.element.replaceChildren(...[
      this.phone ? null : button(hidden ? `Fields: ${hidden} hidden` : "Fields", anchor => this.openFields(anchor), hidden),
      this.filterButton,
      this.sortButton,
      button(group ? `Group: ${group}` : "Group", anchor => this.openGroup(anchor), group),
      this.heightButton,
      findControl,
      this.grid.hasPrivateChanges ? this.privateBar() : null
    ].filter(Boolean))
  }

  // #102: the parts of the view that are this member's own, as they are now.
  privateParts() {
    const { view } = this
    const named = {
      filters: () => `Filter: ${conditionsOf(view.filters).length || "none"}`,
      sorts: () => `Sort: ${view.sorts.length || "none"}`,
      group_by: () => `Group: ${(view.group_by && this.field(view.group_by.field)?.name) || "none"}`,
      hidden_fields: () => `Fields: ${view.hidden_fields.length || "none"} hidden`,
      field_order: () => "Field order",
      row_height: () => `Row height: ${capitalized(view.row_height || "compact")}`,
      field_widths: () => "Field widths",
      frozen_fields: () => `Frozen fields: ${view.frozen_fields}`,
      summaries: () => "Summaries"
    }
    return this.grid.privateView.parts.map(part => named[part]())
  }

  privateBar() {
    const bar = element("div", { className: "grid-toolbar__private", role: "group", "aria-label": "Private view changes" })
    bar.append(element("span", { className: "label muted grid-toolbar__private-label", text: [ ...this.privateParts(), "Only for you" ].join(" · ") }))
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

  // Saves for everyone at once: a board's and a calendar's own settings
  // (layouts/toolbar.js), which are not private (#102).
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
          this.applyPrivate(box.checked ? { show: [ field.key ] } : { hide: [ field.key ] }, status)
        })
        list.append(element("li", { className: "field--check" }, box, element("label", { for: box.id, text: field.name })))
      })
      body.append(list, status)
    } })
  }

  // The fields a member may filter by: those with operators (not one
  // derived from a table they may not view).
  get filterable() {
    return this.fields.filter(field => field.operators.length > 0)
  }

  // added: a filter to start with (the header's "Filter by this field").
  // The panel shows one list joined by "and" (match all) or "or" (match
  // any); a list that mixes both, set through the API, can only be cleared.
  openFilters(anchor, added) {
    openPanel({ anchor, title: "Filters", returnTo: this.opener(anchor), build: body => {
      const status = this.status()
      // A live update can change the view without changing the open panel.
      let applied = this.view.filters
      const shape = filterShape(applied)
      if (!shape) return this.mixedFilters(body, status, applied)
      this.match = shape.match
      this.drafts = shape.conditions.map(filter => ({ ...filter }))
      if (added) this.drafts.push(added)
      const rows = element("div", { className: "popup__rows" })
      const off = element("p", { className: "hint grid-toolbar__off" })
      const save = () => {
        const complete = this.drafts.filter(filter => this.complete(filter))
        status.textContent = complete.length < this.drafts.length ? "Choose a value for each filter to use it." : ""
        const filters = filtersFor(this.match, complete)
        const changes = filterChanges(applied, filters)
        applied = filters
        if (changes.remove_filters.length || changes.add_filters.length) this.applyPrivate(changes, status)
        mark()
      }
      // #102: each filter that is this member's own says so, and so do the view's they took away.
      const mark = () => {
        const mine = this.grid.privateView.hasFilters
        const saved = conditionsOf(this.grid.privateView.saved.filters).map(conditionKey)
        this.drafts.forEach((filter, index) => {
          const badge = rows.children[index]?.querySelector(".grid-toolbar__mine")
          if (badge) badge.hidden = !mine || saved.includes(conditionKey(filter))
        })
        const kept = conditionsOf(this.view.filters).map(conditionKey)
        const gone = mine ? saved.filter(key => !kept.includes(key)).length : 0
        off.hidden = gone === 0
        off.textContent = gone === 1 ? "1 of the view's filters is off for you." : `${gone} of the view's filters are off for you.`
      }
      const match = select("Match", MATCHES, this.match)
      match.addEventListener("change", () => {
        this.match = match.value
        draw()
        save()
      })
      const matchRow = element("div", { className: "popup__row grid-filters__match" }, element("span", { className: "label muted", text: "Match" }), match)
      // focus: [ a filter's place, its control's label ], for the keyboard to stay where it was.
      const draw = focus => {
        matchRow.hidden = this.drafts.length < 2
        rows.replaceChildren(...this.drafts.map((filter, index) => this.filterRow(filter, index, draw, save)))
        if (this.drafts.length === 0) rows.append(element("p", { className: "muted", text: "No filters: every row shows." }))
        if (focus) (rows.children[focus[0]]?.querySelector(`[aria-label="${focus[1]}"]`) || add).focus()
        mark()
      }
      const add = element("button", { type: "button", className: "button", text: "Add a filter", onclick: () => {
        const field = this.filterable[0]
        if (!field) return
        this.drafts.push({ field: field.key, op: field.operators[0] })
        draw()
        rows.lastElementChild?.querySelector("select")?.focus()
      } })
      draw()
      body.append(matchRow, rows, off, add, status)
      if (added) save()
    } })
  }

  // Filters this panel cannot show: say so, and offer to clear them.
  mixedFilters(body, status, filters) {
    const clear = element("button", { type: "button", className: "button", text: "Clear the filters", onclick: () => {
      this.applyPrivate(filterChanges(filters, []), status)
    } })
    body.append(element("p", { className: "muted", text: `This view has ${conditionsOf(filters).length} filters, some matching all and some any, set through the API. This panel cannot change them; clear them to start again here.` }), clear, status)
  }

  complete(filter) {
    if (NO_VALUE.includes(filter.op)) return true
    const value = filter.value
    return Array.isArray(value) ? value.length > 0 : value !== undefined && value !== null && String(value).trim() !== ""
  }

  filterRow(filter, index, draw, save) {
    const field = this.field(filter.field) || this.filterable[0]
    const fieldSelect = select("Field", this.filterable.map(f => [ f.name, f.key ]), field.key)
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
    const joined = index === 0 ? "Where" : this.match === "any" ? "or" : "and"
    return element("div", { className: "popup__row" }, element("span", { className: "label muted", text: joined }), fieldSelect, opSelect, value, remove, this.mineBadge())
  }

  // The mark on a filter or sort that is this member's own (shown by the panel).
  mineBadge() {
    return element("span", { className: "grid-toolbar__mine", text: "Only for you", hidden: true })
  }

  // The value input that suits the field and operator.
  valueInput(field, filter, changed) {
    const many = MANY.includes(filter.op)
    if (filter.op === "within") {
      const input = select("Value", [ [ "Choose…", "" ], ...RELATIVE_DATES ], filter.value)
      input.addEventListener("change", () => changed(input.value))
      return input
    }
    if (field.type === "link") return this.linkedRows(field, filter, changed)
    const listed = this.listedOptions(field)
    let input
    if (listed) {
      input = select("Value", many ? listed : [ [ "Choose…", "" ], ...listed ], many ? (filter.value || []).map(String) : filter.value, many ? { multiple: true, size: Math.min(5, listed.length) } : {})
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

  // #77: rows of the linked table to filter by, found by title on the
  // server (the link editor's search, which answers only a member who may
  // view that table). The rows chosen stay listed, ticked, above the ones found.
  linkedRows(field, filter, changed) {
    const url = `/pages/${this.grid.tableId}/fields/${field.id}/link_rows.json`
    const chosen = new Map((filter.value || []).map(id => [ Number(id), null ]))
    const id = `grid-filter-rows-${++pickers}`
    const search = element("input", { className: "input", type: "search", "aria-label": "Find a row", placeholder: "Find a row", "aria-controls": id })
    const list = element("select", { className: "input", id, multiple: true, size: 5, "aria-label": "Value" })
    const note = element("span", { className: "hint", role: "status" })
    let found = []
    let asked = 0
    const draw = () => {
      const options = [ ...[ ...chosen ].map(([ rowId, title ]) => [ rowId, title ]), ...found.filter(row => !chosen.has(row.id)).map(row => [ row.id, row.title ]) ]
      list.replaceChildren(...options.map(([ rowId, title ]) => {
        const option = element("option", { value: String(rowId), text: title ?? "…" })
        option.selected = chosen.has(rowId)
        return option
      }))
    }
    const ask = async query => {
      const mine = ++asked
      const answer = await this.grid.read(`${url}?${query}`)
      if (mine !== asked) return null
      if (!answer.ok) note.textContent = "You cannot see the rows of the linked table."
      return answer.ok ? answer.data.rows : null
    }
    const find = async () => {
      const rows = await ask(`q=${encodeURIComponent(search.value.trim())}`)
      if (rows) found = rows.map(row => ({ id: row.id, title: row.title || "Untitled" }))
      draw()
    }
    list.addEventListener("change", () => {
      const ticked = new Set([ ...list.selectedOptions ].map(option => Number(option.value)))
      ;[ ...chosen.keys() ].forEach(rowId => ticked.has(rowId) || chosen.delete(rowId))
      ticked.forEach(rowId => chosen.has(rowId) || chosen.set(rowId, found.find(row => row.id === rowId)?.title ?? "…"))
      changed([ ...chosen.keys() ])
    })
    let timer
    search.addEventListener("input", () => {
      clearTimeout(timer)
      timer = setTimeout(find, 250)
    })
    ;(async () => {
      if (chosen.size) {
        const rows = await this.grid.read(`${url}?ids=${[ ...chosen.keys() ].join(",")}`)
        if (rows.ok) rows.data.rows.forEach(row => chosen.set(row.id, row.title || "Untitled"))
        ;[ ...chosen ].forEach(([ rowId, title ]) => title === null && chosen.set(rowId, "A row that was deleted"))
      }
      await find()
    })()
    draw()
    return element("span", { className: "grid-filters__rows" }, search, list, note)
  }

  // [label, value] for fields whose values are a list to pick from.
  listedOptions(field) {
    if (field.type === "checkbox") return [ [ "Ticked", "true" ], [ "Not ticked", "false" ] ]
    if (field.options?.result_type === "boolean") return [ [ "TRUE", "true" ], [ "FALSE", "false" ] ] // M6: a formula giving TRUE or FALSE
    // #77: "Me" is whoever reads the view, so one shared view shows each member their own rows.
    if (field.type === "person") return [ [ "Me (whoever is looking)", "me" ], ...[ ...this.grid.members.values() ].map(member => [ member.name, String(member.id) ]) ]
    if (field.options?.choices) return field.options.choices.map(choice => [ choice.name, choice.id ])
    return null
  }

  openSorts(anchor) {
    openPanel({ anchor, title: "Sorts", returnTo: this.opener(anchor), build: body => {
      const sortable = this.fields.filter(field => field.sortable)
      let applied = this.view.sorts
      let sorts = applied.map(sort => ({ direction: "asc", ...sort }))
      const rows = element("div", { className: "popup__rows" })
      const status = this.status()
      const off = element("p", { className: "hint grid-toolbar__off" })
      const save = () => {
        this.applyPrivate(sortChanges(applied, sorts), status)
        applied = sorts.map(sort => ({ ...sort }))
        mark()
      }
      // #102: each sort that is this member's own says so, and so do the view's they took away.
      const mark = () => {
        const mine = this.grid.privateView.hasSorts
        const saved = this.grid.privateView.saved.sorts.map(sortKey)
        sorts.forEach((sort, index) => {
          const badge = rows.children[index]?.querySelector(".grid-toolbar__mine")
          if (badge) badge.hidden = !mine || saved.includes(sortKey(sort))
        })
        const gone = mine ? this.grid.privateView.saved.sorts.filter(old => !this.view.sorts.some(sort => sort.field === old.field)).length : 0
        off.hidden = gone === 0
        off.textContent = gone === 1 ? "1 of the view's sorts is off for you." : `${gone} of the view's sorts are off for you.`
      }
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
          return element("div", { className: "popup__row" }, element("span", { className: "label muted", text: index === 0 ? "Sort by" : "then by" }), field, direction, remove, this.mineBadge())
        }))
        if (sorts.length === 0) rows.append(element("p", { className: "muted", text: "No sorts: rows keep the table's order." }))
        mark()
      }
      const add = element("button", { type: "button", className: "button", text: "Add a sort", onclick: () => {
        if (sorts.length >= 5) return
        const unused = sortable.find(field => !sorts.some(sort => sort.field === field.key)) || sortable[0]
        sorts.push({ field: unused.key, direction: "asc" })
        draw()
        save()
      } })
      draw()
      body.append(rows, off, add, status)
    } })
  }

  openRowHeight(anchor) {
    openPanel({ anchor, title: "Row height", returnTo: this.opener(anchor), build: body => {
      const status = this.status()
      const current = this.grid.rowHeightName || "compact"
      const group = element("div", { className: "popup__list", role: "radiogroup", "aria-label": "Row height" })
      ROW_HEIGHT_OPTIONS.forEach(([ value, label, note ]) => {
        const input = element("input", { type: "radio", name: "grid-row-height", id: `grid-row-height-${value}`, value })
        input.checked = current === value
        input.addEventListener("change", () => {
          if (!input.checked) return
          this.grid.setRowHeight(value)
          status.textContent = this.grid.hasPrivateChanges ? "Only for you." : "Matches the shared view."
        })
        group.append(element("div", { className: "field--check" }, input, element("label", { for: input.id, text: `${label} (${note})` })))
      })
      body.append(group, status)
    } })
  }

  openGroup(anchor) {
    openPanel({ anchor, title: "Group", returnTo: this.opener(anchor), build: body => {
      const status = this.status()
      const group = this.view.group_by || {}
      const field = select("Group by", [ [ "Not grouped", "" ], ...this.fields.filter(f => f.sortable).map(f => [ f.name, f.key ]) ], group.field)
      const direction = select("Group order", [ [ "Ascending", "asc" ], [ "Descending", "desc" ] ], group.direction || "asc")
      const save = () => this.applyPrivate({ group_by: field.value ? { field: field.value, direction: direction.value } : null }, status)
      field.addEventListener("change", save)
      direction.addEventListener("change", save)
      body.append(element("div", { className: "popup__row" }, element("span", { className: "label muted", text: "Group by" }), field, direction), status)
    } })
  }
}

Object.assign(Toolbar.prototype, findBar)
