import { Toolbar } from "grid/toolbar"
import { conditionsOf } from "grid/view_settings"
import { openPanel, element, select } from "grid/menu"
import { isPhone } from "phone"

// The controls above a board or a calendar: the grid's filters and sorts
// (its Toolbar, reused), plus what these layouts keep: the fields shown on
// cards, the board's field and its columns, the calendar's date fields.
// Each change sends only the item it changes, as the grid's controls do.
export class LayoutToolbar extends Toolbar {
  render() {
    const { view } = this
    const button = (text, open, active) => element("button", {
      type: "button", className: `button grid-toolbar__button${active ? " grid-toolbar__button--on" : ""}`,
      "aria-haspopup": "dialog", text, onclick: event => open(event.currentTarget)
    })
    const filters = conditionsOf(view.filters).length
    const sorts = view.sorts.length
    this.filterButton = button(filters ? `Filter: ${filters}` : "Filter", anchor => this.openFilters(anchor), filters)
    this.sortButton = button(sorts ? `Sort: ${sorts}` : "Sort", anchor => this.openSorts(anchor), sorts)
    if (!this.grid.editable) return this.viewerBar()
    const buttons = []
    // On a phone the layout's own settings are left to a larger screen (M14).
    if (isPhone()) {
      return this.element.replaceChildren(...[
        this.filterButton,
        this.sortButton,
        this.grid.hasPrivateChanges ? this.privateBar() : null
      ].filter(Boolean))
    }
    if (view.layout === "board") {
      const group = view.group_by && this.field(view.group_by.field)?.name
      const hidden = view.hidden_columns.length
      buttons.push(button(group ? `Columns by: ${group}` : "Choose a field for columns", anchor => this.openBoardField(anchor), !group))
      if (group) buttons.push(button(hidden ? `Columns: ${hidden} hidden` : "Columns", anchor => this.openColumns(anchor), hidden))
    } else {
      const date = this.field(view.date_field)?.name
      buttons.push(button(date ? `Dates: ${date}` : "Choose a date field", anchor => this.openDates(anchor), !date))
    }
    const cards = view.card_fields.length
    buttons.push(button(cards ? `Card fields: ${cards}` : "Card fields", anchor => this.openCardFields(anchor), false))
    buttons.push(this.filterButton, this.sortButton)
    if (this.grid.hasPrivateChanges) buttons.push(this.privateBar())
    this.element.replaceChildren(...buttons)
  }

  // A viewer gets private Filter and Sort controls, plus what the layout uses.
  viewerBar() {
    const { view } = this
    const said = [
      view.layout === "board" && this.field(view.group_by?.field) && `columns by ${this.field(view.group_by.field).name}`,
      view.layout === "calendar" && this.field(view.date_field) && `dates from ${this.field(view.date_field).name}`
    ].filter(Boolean)
    this.element.replaceChildren(...[
      this.filterButton,
      this.sortButton,
      this.grid.hasPrivateChanges ? this.privateBar() : null,
      said.length ? element("p", { className: "muted label", text: `This view: ${said.join(" · ")}.` }) : null
    ].filter(Boolean))
  }

  // Which fields show on each card, after the title (a few).
  openCardFields(anchor) {
    openPanel({ anchor, title: "Fields on cards", build: body => {
      const status = this.status()
      const list = element("ul", { className: "popup__list" })
      this.fields.filter(field => !field.primary).forEach(field => {
        const box = element("input", { type: "checkbox", id: `card-field-${field.key}` })
        box.checked = this.view.card_fields.includes(field.key)
        box.addEventListener("change", () => {
          if (box.checked && this.view.card_fields.length >= 6) {
            box.checked = false
            status.textContent = "A card shows at most 6 fields."
            return
          }
          this.save(box.checked ? { show_on_cards: [ field.key ] } : { hide_on_cards: [ field.key ] }, status)
        })
        list.append(element("li", { className: "field--check" }, box, element("label", { for: box.id, text: field.name })))
      })
      body.append(list, status)
    } })
  }

  // The single select whose choices are the board's columns.
  openBoardField(anchor) {
    openPanel({ anchor, title: "Columns by", build: body => {
      const status = this.status()
      const selects = this.fields.filter(field => field.type === "single_select")
      if (selects.length === 0) {
        body.append(element("p", { className: "muted", text: "This table has no single select field. Add one under Fields below, then choose it here." }))
        return
      }
      const current = this.view.group_by?.field
      const choice = select("Columns by", [ ...(current ? [] : [ [ "Choose a field…", "" ] ]), ...selects.map(field => [ field.name, field.key ]) ], current)
      choice.addEventListener("change", () => choice.value && this.save({ group_by: { field: choice.value, direction: "asc" } }, status))
      body.append(element("div", { className: "popup__row" }, element("span", { className: "label muted", text: "Columns by" }), choice), status)
    } })
  }

  // Each column shown or hidden.
  openColumns(anchor) {
    openPanel({ anchor, title: "Columns", build: body => {
      const status = this.status()
      const list = element("ul", { className: "popup__list" })
      this.grid.columns.forEach(column => {
        const box = element("input", { type: "checkbox", id: `board-show-column-${column.id}` })
        box.checked = !this.view.hidden_columns.includes(column.id)
        box.addEventListener("change", () => this.save(box.checked ? { show_columns: [ column.id ] } : { hide_columns: [ column.id ] }, status))
        list.append(element("li", { className: "field--check" }, box, element("label", { for: box.id, text: column.name })))
      })
      body.append(list, status)
    } })
  }

  // The calendar's date field, and the end date that makes a row span days.
  openDates(anchor) {
    openPanel({ anchor, title: "Dates", build: body => {
      const status = this.status()
      const dates = this.fields.filter(field => field.type === "date" || (field.type === "formula" && [ "date", "datetime" ].includes(field.options?.result_type)))
      if (dates.length === 0) {
        body.append(element("p", { className: "muted", text: "This table has no date field. Add one under Fields below, then choose it here." }))
        return
      }
      const start = select("Date", [ ...(this.view.date_field ? [] : [ [ "Choose a field…", "" ] ]), ...dates.map(field => [ field.name, field.key ]) ], this.view.date_field)
      const end = select("End date", [ [ "No end date", "" ], ...dates.map(field => [ field.name, field.key ]) ], this.view.end_date_field || "")
      start.addEventListener("change", () => start.value && this.save({ date_field: start.value }, status))
      end.addEventListener("change", () => this.save({ end_date_field: end.value || null }, status))
      body.append(
        element("div", { className: "popup__row" }, element("span", { className: "label muted", text: "On the day in" }), start),
        element("div", { className: "popup__row" }, element("span", { className: "label muted", text: "Until" }), end),
        status
      )
    } })
  }
}
