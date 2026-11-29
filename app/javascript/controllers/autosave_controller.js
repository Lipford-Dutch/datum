import { Controller } from "@hotwired/stimulus"

// Saves a form shortly after a change, without reloading the page, and says
// whether it saved. One save at a time; a change during a save saves again.
// While the form is invalid (Lexxy marks it so while a file uploads) it waits
// and says why; the change that ends the upload saves it.
export default class extends Controller {
  static targets = [ "status" ]
  static values = { delay: { type: Number, default: 500 } }

  disconnect() {
    if (this.timer) this.save({ keepalive: true })
  }

  change() {
    clearTimeout(this.timer)
    this.timer = setTimeout(() => this.save(), this.delayValue)
    this.show("Not saved yet")
  }

  submit(event) {
    event.preventDefault()
    this.save()
  }

  async save({ keepalive = false } = {}) {
    clearTimeout(this.timer)
    this.timer = null
    if (this.saving) {
      this.pending = true
      return
    }
    const invalid = this.element.querySelector(":invalid")
    if (invalid) {
      this.show(invalid.validationMessage || "Not saved yet")
      return
    }

    this.saving = true
    this.show("Saving…")
    try {
      const response = await fetch(this.element.action, {
        method: "POST",
        body: new FormData(this.element),
        headers: { "Accept": "application/json" },
        keepalive
      })
      if (response.ok) {
        this.show("Saved")
      } else {
        const { error } = await response.json().catch(() => ({}))
        this.show(error ? `Not saved: ${error}` : "Not saved. Try again.")
      }
    } catch {
      this.show("Not saved. Check the connection and try again.")
    } finally {
      this.saving = false
      if (this.pending) {
        this.pending = false
        this.save()
      }
    }
  }

  show(message) {
    if (this.hasStatusTarget) this.statusTarget.textContent = message
  }
}
