import { Controller } from "@hotwired/stimulus"

// A button that asks "are you sure?" is drawn disabled (ApplicationHelper's
// button_to). By the time this connects, application.js has told Turbo how to
// ask, so the button may be pressed.
export default class extends Controller {
  connect() {
    this.element.disabled = false
  }
}
