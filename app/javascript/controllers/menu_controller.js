import { Controller } from "@hotwired/stimulus"

// Closes a <details> dropdown menu on Escape or a click outside it.
// Returns focus to the menu's <summary> when closed from the keyboard.
export default class extends Controller {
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
}
