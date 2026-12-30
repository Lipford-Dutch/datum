import { Editor } from "grid/editors/base"
import { get, send } from "grid/api"

let lists = 0

// Linking rows: the rows linked now, then the other table's rows to add,
// found on the server by title as the member types (the ones changed most
// recently first while nothing is typed). Enter on a row adds it, or, on a
// row already linked, removes it; each is saved at once, one link at a time
// (the server changes the list, never a list sent from here). "Add a row"
// makes a row in the other table from what was typed and links it. Escape
// or Tab closes.
export class LinkEditor extends Editor {
  build() {
    this.element.classList.add("grid-editor--list", "grid-editor--link")
    const id = `grid-links-${++lists}`
    this.input = document.createElement("input")
    this.input.className = "grid-editor__input"
    this.input.autocomplete = "off"
    this.input.setAttribute("role", "combobox")
    this.input.setAttribute("aria-label", `Find a row to link in ${this.field.name}`)
    this.input.setAttribute("aria-expanded", "true")
    this.input.setAttribute("aria-controls", id)
    this.input.setAttribute("aria-autocomplete", "list")
    this.input.placeholder = "Find a row. Enter links it"
    this.input.value = this.initial ?? ""
    this.list = document.createElement("ul")
    this.list.id = id
    this.list.className = "grid-editor__list"
    this.list.setAttribute("role", "listbox")
    this.list.setAttribute("aria-label", this.field.name)
    this.status = document.createElement("p")
    this.status.className = "grid-editor__status hint"
    this.status.setAttribute("role", "status")
    this.element.append(this.input, this.list, this.status)

    this.found = []
    this.input.addEventListener("input", () => this.search())
    this.input.addEventListener("keydown", event => this.key(event))
    this.list.addEventListener("pointerdown", event => event.preventDefault())
    this.list.addEventListener("click", event => {
      const item = event.target.closest("[role=option]")
      if (item) this.pick(Number(item.dataset.index))
    })
    this.show(0)
    this.search()
    this.after?.from(this.value).then(value => {
      this.after = null
      this.value = value
      if (!this.done) this.show(this.active)
    })
  }

  focus() {
    this.input.focus()
  }

  get linked() {
    return this.value?.rows || []
  }

  // Asks the server for rows matching the text; an answer to older text is dropped.
  async search() {
    const text = this.input.value.trim()
    const asked = (this.asked = (this.asked || 0) + 1)
    const answer = await get(`/pages/${this.ctx.tableId}/fields/${this.field.id}/link_rows.json?q=${encodeURIComponent(text)}`, { left: () => this.done || this.ctx.left() })
    if (asked !== this.asked || this.done) return
    if (!answer.ok) {
      this.found = []
      this.status.textContent = answer.errors.join(" ")
    } else {
      this.target = answer.data.table
      this.found = answer.data.rows
      this.status.textContent = ""
    }
    this.show(this.active ?? 0)
  }

  items() {
    const text = this.input.value.trim().toLowerCase()
    const ids = new Set(this.linked.map(row => row.id))
    const linked = this.linked.filter(row => !text || (row.title || "").toLowerCase().includes(text)).map(row => ({ ...row, linked: true }))
    const others = this.found.filter(row => !ids.has(row.id))
    const items = [ ...linked, ...others ]
    const typed = this.input.value.trim()
    if (typed && this.target?.editable && this.target.primary && !this.found.some(row => (row.title || "").toLowerCase() === text)) {
      items.push({ create: typed, title: `Add a row “${typed}” to ${this.target.name}` })
    }
    return items
  }

  show(active) {
    this.shown = this.items()
    this.active = Math.max(0, Math.min(active, this.shown.length - 1))
    this.list.replaceChildren(...this.shown.map((item, index) => {
      const li = document.createElement("li")
      li.id = `${this.list.id}-${index}`
      li.dataset.index = index
      li.setAttribute("role", "option")
      li.setAttribute("aria-selected", String(Boolean(item.linked)))
      li.className = "grid-editor__option" + (index === this.active ? " grid-editor__option--active" : "") + (item.create ? " grid-editor__option--add" : "")
      li.textContent = item.create ? item.title : item.title || "Untitled"
      if (item.linked) li.title = "Enter removes this link"
      return li
    }))
    if (this.shown.length === 0) {
      const li = document.createElement("li")
      li.className = "grid-editor__empty"
      li.textContent = this.input.value.trim() ? "No rows match." : "No rows to link yet."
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
      if (this.shown.length) this.pick(this.active)
    } else if (event.key === "Escape" || event.key === "Tab") {
      event.preventDefault()
      this.finish({ commit: false, move: event.key === "Tab" ? (event.shiftKey ? "left" : "right") : null })
    }
  }

  // Adds, removes or makes-and-adds one row, saved at once.
  async pick(index) {
    const item = this.shown[index]
    if (!item || this.busy) return
    this.busy = true
    this.status.textContent = "Saving…"
    let { linked } = item, ops
    if (item.create) {
      const made = await send("POST", `/pages/${this.target.id}/rows`, { values: { [this.target.primary]: item.create } })
      if (!made.ok) return this.failed(made.errors.join(" "))
      ops = { add: [ made.data.row.id ] }
      this.input.value = ""
    } else {
      const { after, value } = this
      const change = () => (linked ? { remove: [ item.id ] } : { add: [ item.id ] })
      // The rows linked before are still being saved: whether this one is among them is known then.
      ops = after ? async () => {
        linked = ((await after.from(value))?.rows || []).some(row => row.id === item.id)
        return change()
      } : change()
    }
    const saved = await this.ctx.saveLinks(this.field, ops)
    if (!saved.ok) return this.failed(saved.error)
    this.value = saved.value
    this.busy = false
    this.status.textContent = linked ? `${item.title || "Untitled"} is no longer linked.` : "Linked."
    if (!this.field.options?.many) return this.finish({ commit: false, move: "down" })
    this.show(index)
    this.search()
  }

  failed(sentence) {
    this.busy = false
    this.status.textContent = ""
    this.problem(sentence)
  }

  typed() {
    return this.input.value
  }

  // Clicking away closes: every change is already saved.
  leave() {
    this.finish({ commit: false })
  }

  read() {
    return { raw: null, value: this.value }
  }
}
