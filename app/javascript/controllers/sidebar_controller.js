import { Controller } from "@hotwired/stimulus"

// Shows and hides the sidebar on narrow screens, where it sits behind a button.
export default class extends Controller {
  static targets = [ "toggle", "panel" ]
  static classes = [ "open" ]

  toggle() {
    this.open = !this.element.classList.contains(this.openClass)
  }

  close() {
    if (this.element.classList.contains(this.openClass)) {
      this.open = false
      this.toggleTarget.focus()
    }
  }

  set open(value) {
    this.element.classList.toggle(this.openClass, value)
    this.toggleTarget.setAttribute("aria-expanded", value)
    this.toggleTarget.setAttribute("aria-label", value ? "Hide pages" : "Show pages")
  }
}
