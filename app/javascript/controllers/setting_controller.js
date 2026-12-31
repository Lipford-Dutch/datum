import { Controller } from "@hotwired/stimulus"
import { typedEarly } from "typed_early"

// One setting of the workspace (#100): it saves when it changes and says so
// in one line, the server's own sentence, as a row's fields do. The Save
// button is for a browser without JavaScript, so it goes once this runs.
export default class extends Controller {
  static targets = [ "save", "status" ]

  connect() {
    if (this.hasSaveTarget) this.saveTarget.hidden = true
    if (typedEarly(this.element).length) this.save() // chosen before this was ready
  }

  submit(event) {
    event.preventDefault()
    this.save()
  }

  async save() {
    const sent = (this.sent || 0) + 1
    this.sent = sent
    this.show("Saving…")
    try {
      const response = await fetch(this.element.action, {
        method: "POST",
        body: new FormData(this.element),
        headers: { "Accept": "application/json" }
      })
      const answer = await response.json().catch(() => ({}))
      if (sent !== this.sent) return // a later change is on its way and will say how it went
      if (response.redirected) this.show("Not saved: you are signed out. Sign in again and choose it again.", true)
      else if (response.ok) this.show(answer.notice || "Saved")
      else this.show(answer.errors ? `Not saved: ${answer.errors.join(" ")}` : "Not saved. Try again.", true)
    } catch {
      if (sent === this.sent) this.show("Not saved. Check the connection and try again.", true)
    }
  }

  show(text, problem = false) {
    this.statusTarget.textContent = text
    this.statusTarget.classList.toggle("save-status--problem", problem)
  }
}
