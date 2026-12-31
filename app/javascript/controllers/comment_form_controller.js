import { Controller } from "@hotwired/stimulus"
import { guardLeaving } from "leaving"

// A comment being written, or edited (edits), is not saved on its own: until
// it is sent, leaving it asks (leaving.js). An empty box has nothing to lose,
// nor has an edit that says what the comment says. refused: the form came back
// with the member's text and why it was not saved.
export default class extends Controller {
  static values = { edits: Boolean, refused: Boolean }

  slight = true // what else is unsaved is the one said

  connect() {
    this.editor = this.element.querySelector("lexxy-editor")
    this.start = () => { this.before ??= this.editor.value }
    if (this.editor.editor) this.start()
    this.element.addEventListener("lexxy:initialize", this.start)
    this.element.addEventListener("turbo:submit-start", this.sending)
    this.element.addEventListener("turbo:submit-end", this.answered)
    this.unguard = guardLeaving(this)
  }

  disconnect() {
    this.element.removeEventListener("lexxy:initialize", this.start)
    this.element.removeEventListener("turbo:submit-start", this.sending)
    this.element.removeEventListener("turbo:submit-end", this.answered)
    this.unguard()
    this.done?.()
  }

  sending = () => { this.answer = new Promise(resolve => { this.done = resolve }) }

  answered = event => {
    this.sent = event.detail.success
    this.answer = null
    this.done?.()
  }

  get unsaved() {
    if (this.sent || this.editor.value === this.abandoned) return false
    if (this.editsValue) return this.refusedValue || (this.before !== undefined && this.editor.value !== this.before)
    return !this.editor.isBlank || this.editor.value.includes("<action-text-attachment")
  }

  get waiting() { return Boolean(this.answer) }

  get problems() { return this.editsValue ? "Your changes to a comment are not saved." : "Your comment is not posted." }

  save() {}

  async settle() {
    await this.answer
    return !this.unsaved
  }

  // Only the text there is: written on, when the row stays after all, it asks again.
  abandon() { this.abandoned = this.editor.value }
}
