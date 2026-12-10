import { Controller } from "@hotwired/stimulus"

// A <details> dropdown. Escape or a click outside closes it, focus going back
// to its <summary> when the keyboard closed it. Where its panel is a
// role="menu", the keyboard works as in one: the down arrow opens it on its
// first item, the arrows, Home and End move, and Tab closes it.
export default class extends Controller {
  connect() {
    this.keydown = event => this.key(event)
    this.element.addEventListener("keydown", this.keydown)
    if (this.menu) this.element.querySelector("summary")?.setAttribute("aria-haspopup", "menu")
  }

  disconnect() {
    this.element.removeEventListener("keydown", this.keydown)
  }

  close(event) {
    if (!this.element.open) return
    this.collapse()
    if (event?.type === "keydown") {
      this.element.querySelector("summary")?.focus()
    }
  }

  clickOutside(event) {
    if (!this.element.open) return
    if (!this.element.contains(event.target)) {
      this.collapse()
    }
  }

  collapse() {
    this.element.open = false
    this.element.querySelectorAll("details[open]").forEach((nested) => { nested.open = false })
  }

  key(event) {
    if (!this.menu || event.altKey || event.ctrlKey || event.metaKey) return
    if (event.key === "Tab") return this.menu.contains(event.target) ? this.collapse() : undefined

    const items = [ ...this.menu.querySelectorAll("[role=menuitem]:not(:disabled)") ]
    const at = items.indexOf(document.activeElement)
    let to
    switch (event.key) {
      case "ArrowDown": to = this.element.open ? items[(at + 1) % items.length] : items[0]; break
      case "ArrowUp": to = at > 0 ? items[at - 1] : items.at(-1); break
      case "Home": to = this.element.open && items[0]; break
      case "End": to = this.element.open && items.at(-1); break
    }
    if (!to) return
    event.preventDefault()
    this.element.open = true
    to.focus()
  }

  get menu() {
    return this.element.querySelector("[role=menu]")
  }
}
