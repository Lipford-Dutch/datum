import { Controller } from "@hotwired/stimulus"
import { Turbo } from "@hotwired/turbo-rails"
import { guardLeaving, soon } from "leaving"
import { typedEarly, writtenEarly } from "typed_early"

// Saves a form shortly after a change, without reloading the page, and says
// whether it saved. One save at a time; a change during a save saves again.
// While the form is invalid (Lexxy marks it so while a file uploads) it waits
// and says why; the change that ends the upload saves it.
//
// Leaving the form by its "Done" link (finish) waits until everything is
// saved, and stays when it cannot be. Leaving the page waits too, and asks
// when something would not save, whatever the reason (leaving.js).
//
// With a version target (the body), each save names the version it started
// from. When someone else saved first the server answers 409: the member's
// text stays in the editor, saving stops, and they choose to load the other
// version or keep theirs (which saves over it, knowingly).
const connected = new Set()
const TEXT = "input[type=text], textarea"

export default class extends Controller {
  static targets = [ "version", "conflict" ]
  static values = { delay: { type: Number, default: 500 }, status: String }

  connect() {
    connected.add(this)
    this.changes = 0
    this.unguard = guardLeaving(this)
    this.takeEarly()
  }

  disconnect() {
    connected.delete(this)
    this.unguard()
    if (this.timer && !this.stopped) this.save({ keepalive: true })
  }

  change() {
    if (this.stopped) return

    this.changed = true
    this.changes++
    clearTimeout(this.timer)
    this.timer = setTimeout(() => this.save(), this.delayValue)
    this.show("Not saved yet")
  }

  // Typed before this was ready (typed_early.js): a change as any other.
  takeEarly() {
    const early = typedEarly(this.element)
    const choice = early.find(field => !field.matches(TEXT))
    if (choice) this.redraw({ target: choice })
    else if (early.length || writtenEarly(this.element)) this.change()
  }

  submit(event) {
    event.preventDefault()
    if (!this.stopped) this.save()
  }

  async finish(event) {
    if (event.metaKey || event.ctrlKey || event.shiftKey || !this.unsaved) return
    const link = event.currentTarget
    event.preventDefault()
    const saved = await soon(this.settle())
    if (saved === undefined) this.show("Still saving. Choose Done again in a moment.")
    if (saved && this.element.isConnected) Turbo.visit(link.href, { frame: link.dataset.turboFrame })
  }

  get unsaved() {
    return Boolean(this.changed || this.waiting)
  }

  // A save is on its way, and not one the member left behind.
  get waiting() {
    return Boolean(this.saving && this.saving !== this.abandoned)
  }

  // Saves what is left, also what was typed while a save was on its way, and
  // answers whether everything is saved. The same text is not tried twice.
  async settle() {
    let tried = null
    for (;;) {
      while (this.saving) await this.saving
      if (!this.changed || this.stopped || tried === this.changes) return !this.unsaved
      tried = this.changes
      await this.save()
    }
  }

  // What is not saved is left behind: the member said so, or it goes another way.
  abandon() {
    clearTimeout(this.timer)
    this.timer = null
    this.pending = false
    this.changed = false
    this.abandoned = this.saving
  }

  // A choice that changes what the form shows (an import's select or box,
  // M13): the whole form is sent the ordinary way and drawn again. A text
  // input's change event is its own save's, not this.
  redraw(event) {
    if (event.target.matches(TEXT)) return

    this.abandon()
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
    this.abandon()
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
      this.refused(invalid.validationMessage || "Not saved yet")
      return
    }

    this.changed = false
    let done, saved
    this.saving = new Promise(resolve => { done = resolve })
    this.show("Saving…")
    try {
      const response = await fetch(this.element.action, {
        method: "POST",
        body: new FormData(this.element),
        headers: { "Accept": "application/json" },
        keepalive
      })
      saved = await this.handle(response)
    } catch {
      this.changed ||= this.waiting
      this.refused("Not saved. Check the connection and try again.")
    } finally {
      this.saving = null
      done()
      if (this.pending && !this.stopped) {
        this.pending = false
        this.save()
      } else if (saved && connected.has(this)) {
        // The title and body share a status. A successful save can uncover a failed one.
        const unsaved = [ ...connected ].filter(form => form.statusValue === this.statusValue && form.unsaved)
        const failed = unsaved.find(form => !form.waiting && !form.timer && form.problems)
        if (failed) this.show(failed.problems)
        else if (!unsaved.some(form => form.waiting)) this.show(unsaved.length ? "Not saved yet" : "Saved")
      }
    }
  }

  async handle(response) {
    const answer = await response.json().catch(() => ({}))
    if (response.redirected || !response.ok) this.changed ||= this.waiting
    if (response.redirected) {
      this.stop("Not saved: you are signed out. Sign in again in another tab; your text is still here.")
    } else if (response.ok) {
      if (this.hasVersionTarget && answer.version !== undefined) this.versionTarget.value = answer.version
      return true
    } else if (response.status === 409 && this.hasConflictTarget) {
      this.theirVersion = answer.version
      this.conflictTarget.hidden = false
      this.stop("Not saved: someone else changed this page.")
    } else if (response.status === 404) {
      this.stop("Not saved: this page was moved to the trash or deleted, or you can no longer edit it.")
    } else {
      this.refused(answer.error ? `Not saved: ${answer.error}` : "Not saved. Try again.")
    }
  }

  stop(message) {
    this.stopped = true
    this.pending = false
    this.refused(message)
  }

  // Said again when the member leaves without this saved.
  refused(message) {
    this.problems = message
    this.show(message)
  }

  show(message) {
    const status = document.getElementById(this.statusValue)
    if (status) status.textContent = message
  }
}
