import { Controller } from "@hotwired/stimulus"
import { Turbo } from "@hotwired/turbo-rails"

// Saves a form shortly after a change, without reloading the page, and says
// whether it saved. One save at a time; a change during a save saves again.
// While the form is invalid (Lexxy marks it so while a file uploads) it waits
// and says why; the change that ends the upload saves it.
//
// Leaving the form by its "Done" link (finish) waits until everything is
// saved, and stays when it cannot be.
//
// With a version target (the body), each save names the version it started
// from. When someone else saved first the server answers 409: the member's
// text stays in the editor, saving stops, and they choose to load the other
// version or keep theirs (which saves over it, knowingly).
export default class extends Controller {
  static targets = [ "version", "conflict" ]
  static values = { delay: { type: Number, default: 500 }, status: String }

  disconnect() {
    if (this.timer && !this.stopped) this.save({ keepalive: true })
  }

  change() {
    if (this.stopped) return

    this.unsaved = true
    clearTimeout(this.timer)
    this.timer = setTimeout(() => this.save(), this.delayValue)
    this.show("Not saved yet")
  }

  submit(event) {
    event.preventDefault()
    if (!this.stopped) this.save()
  }

  async finish(event) {
    if (event.metaKey || event.ctrlKey || event.shiftKey || !(this.unsaved || this.saving)) return
    const link = event.currentTarget
    event.preventDefault()
    if (!this.stopped && this.unsaved) await this.save()
    while (this.saving) await this.saving
    if (!this.unsaved && this.element.isConnected) Turbo.visit(link.href, { frame: link.dataset.turboFrame })
  }

  // A choice that changes what the form shows (an import's select or box,
  // M13): the whole form is sent the ordinary way and drawn again. A text
  // input's change event is its own save's, not this.
  redraw(event) {
    if (event.target.matches("input[type=text], textarea")) return

    clearTimeout(this.timer)
    this.timer = null
    this.element.requestSubmit()
  }

  keepMine() {
    this.versionTarget.value = this.theirVersion
    this.conflictTarget.hidden = true
    this.stopped = false
    this.save()
  }

  loadTheirs() {
    this.stopped = true
    clearTimeout(this.timer)
    this.timer = null
    Turbo.visit(window.location.href, { action: "replace" })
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

    this.unsaved = false
    let done
    this.saving = new Promise(resolve => { done = resolve })
    this.show("Saving…")
    try {
      const response = await fetch(this.element.action, {
        method: "POST",
        body: new FormData(this.element),
        headers: { "Accept": "application/json" },
        keepalive
      })
      await this.handle(response)
    } catch {
      this.unsaved = true
      this.show("Not saved. Check the connection and try again.")
    } finally {
      this.saving = null
      done()
      if (this.pending && !this.stopped) {
        this.pending = false
        this.save()
      }
    }
  }

  async handle(response) {
    const answer = await response.json().catch(() => ({}))
    if (response.redirected || !response.ok) this.unsaved = true
    if (response.redirected) {
      this.stop("Not saved: you are signed out. Sign in again in another tab; your text is still here.")
    } else if (response.ok) {
      if (this.hasVersionTarget && answer.version !== undefined) this.versionTarget.value = answer.version
      this.show("Saved")
    } else if (response.status === 409 && this.hasConflictTarget) {
      this.theirVersion = answer.version
      this.conflictTarget.hidden = false
      this.stop("Not saved: someone else changed this page.")
    } else if (response.status === 404) {
      this.stop("Not saved: this page was moved to the trash or deleted, or you can no longer edit it.")
    } else {
      this.show(answer.error ? `Not saved: ${answer.error}` : "Not saved. Try again.")
    }
  }

  stop(message) {
    this.stopped = true
    this.pending = false
    this.show(message)
  }

  show(message) {
    const status = document.getElementById(this.statusValue)
    if (status) status.textContent = message
  }
}
