import { Editor } from "grid/editors/base"
import { choiceChip } from "grid/cells/select"

let lists = 0

// A filterable list: single select, multi select and person. Typing filters;
// the arrows move; Enter picks (single) or ticks (multi); Tab saves and
// moves right; Escape cancels. An editor of the table may add a choice that
// is not there yet.
export class ListEditor extends Editor {
  get multiple() {
    return false
  }

  // [{ id, name }]
  options() {
    return this.field.options?.choices || []
  }

  canAdd() {
    return this.ctx.editable
  }

  // Whether an option is drawn as its choice's chip (a select; never a person).
  get chips() {
    return true
  }

  build() {
    this.element.classList.add("grid-editor--list")
    this.chosen = new Set([].concat(this.value ?? []))
    const id = `grid-list-${++lists}`
    this.input = document.createElement("input")
    this.input.className = "grid-editor__input"
    this.input.autocomplete = "off"
    this.input.setAttribute("role", "combobox")
    this.input.setAttribute("aria-label", this.field.name)
    this.input.setAttribute("aria-expanded", "true")
    this.input.setAttribute("aria-controls", id)
    this.input.setAttribute("aria-autocomplete", "list")
    this.input.placeholder = this.multiple ? "Find a choice. Enter ticks, Tab saves" : "Find a choice"
    this.input.value = this.initial ?? ""
    this.list = document.createElement("ul")
    this.list.id = id
    this.list.className = "grid-editor__list"
    this.list.setAttribute("role", "listbox")
    this.list.setAttribute("aria-label", this.field.name)
    if (this.multiple) this.list.setAttribute("aria-multiselectable", "true")
    this.element.append(this.input, this.list)

    this.input.addEventListener("input", () => this.show(0))
    this.input.addEventListener("keydown", event => this.key(event))
    this.list.addEventListener("pointerdown", event => event.preventDefault())
    this.list.addEventListener("click", event => {
      const item = event.target.closest("[role=option]")
      if (item) this.pick(Number(item.dataset.index))
    })
    this.show(0)
  }

  focus() {
    this.input.focus()
  }

  // The options that match the filter text, then "Add" when nothing is called that.
  matching() {
    const text = this.input.value.trim()
    const lower = text.toLowerCase()
    const found = this.options().filter(option => option.name.toLowerCase().includes(lower))
    const items = (!this.multiple && !text ? [ { id: null, name: "Empty" } ] : []).concat(found)
    if (text && this.canAdd() && !this.options().some(option => option.name.toLowerCase() === lower)) {
      items.push({ add: text, name: `Add a choice “${text}”` })
    }
    return items
  }

  show(active) {
    this.items = this.matching()
    this.active = Math.max(0, Math.min(active, this.items.length - 1))
    this.list.replaceChildren(...this.items.map((item, index) => {
      const li = document.createElement("li")
      li.id = `${this.list.id}-${index}`
      li.dataset.index = index
      li.setAttribute("role", "option")
      li.className = "grid-editor__option" + (index === this.active ? " grid-editor__option--active" : "") + (item.add ? " grid-editor__option--add" : "")
      li.setAttribute("aria-selected", String(this.multiple ? this.chosen.has(item.id) : item.id === [].concat(this.value ?? [])[0] && !item.add))
      if (this.chips && item.id && !item.add) li.append(choiceChip(item))
      else li.textContent = item.name
      return li
    }))
    if (this.items.length === 0) {
      const li = document.createElement("li")
      li.className = "grid-editor__empty"
      li.textContent = "No choices match."
      this.list.append(li)
      this.input.removeAttribute("aria-activedescendant")
    } else {
      this.input.setAttribute("aria-activedescendant", `${this.list.id}-${this.active}`)
      this.list.children[this.active]?.scrollIntoView({ block: "nearest" })
    }
  }

  key(event) {
    if (event.key === "ArrowDown" || event.key === "ArrowUp") {
      event.preventDefault()
      this.show(this.active + (event.key === "ArrowDown" ? 1 : -1))
    } else if (event.key === "Enter" && !event.shiftKey) {
      event.preventDefault()
      if (this.items.length) this.pick(this.active)
    } else {
      this.finishingKeys(event, { enter: false })
    }
  }

  async pick(index) {
    let item = this.items[index]
    if (!item) return
    this.touched = true
    if (item.add) {
      item = await this.ctx.addChoice(this.field, item.add)
      if (!item) return
      this.input.value = ""
    }
    if (this.multiple) {
      this.chosen.has(item.id) ? this.chosen.delete(item.id) : this.chosen.add(item.id)
      this.show(index)
    } else {
      this.picked = item.id
      this.commit("down")
    }
  }

  typed() {
    if (this.multiple) return this.options().filter(option => this.chosen.has(option.id)).map(option => option.name).join(", ")
    const picked = this.options().find(option => option.id === (this.picked ?? [].concat(this.value ?? [])[0]))
    return this.input.value || picked?.name || ""
  }

  // Clicking away from a single choice keeps what was there.
  leave() {
    this.multiple ? this.commit(null) : this.cancel()
  }

  read() {
    if (this.multiple) {
      const order = this.options().map(option => option.id)
      const ids = [ ...this.chosen ].filter(id => order.includes(id)).sort((a, b) => order.indexOf(a) - order.indexOf(b))
      return { raw: ids, value: ids.length ? ids : null }
    }
    const id = this.picked === undefined ? [].concat(this.value ?? [])[0] ?? null : this.picked
    return { raw: id ?? "", value: id }
  }
}

export class MultiListEditor extends ListEditor {
  get multiple() {
    return true
  }
}

// Members: the active ones, and whoever the cell names now.
export class PersonEditor extends ListEditor {
  options() {
    return [ ...this.ctx.members.values() ].filter(member => member.active || member.id === this.value)
  }

  canAdd() {
    return false
  }

  get chips() {
    return false
  }
}
