// A comment being written, or edited (data-edits), is not saved on its own:
// until it is sent, leaving it asks (leaving.js). An empty box has nothing to
// lose, nor has an edit that says what the editor said when it opened.
// data-refused: the form came back with the member's text and why it was not
// saved.
//
// This is not a Stimulus controller: a controller may come seconds after the
// editor takes typing, and this must be here before it does. It is loaded
// with the editor.

// What each editor said as it opened. It says so (lexxy:initialize) in the
// same step that lets it be typed in, so nothing typed is in this, and until
// then what it says now is that text. It is not the text the server sent: the
// editor leaves out what it does not take. An editor moved in the page opens
// again with what was typed, so only the first time counts.
const opened = new WeakMap()
document.addEventListener("lexxy:initialize", ({ target }) => {
  if (!opened.has(target)) opened.set(target, target.value)
})

class Comment {
  slight = true // what else is unsaved is the one said

  constructor(form) {
    this.element = form
  }

  get editor() { return this.element.querySelector("lexxy-editor") }

  get edits() { return "edits" in this.element.dataset }

  get unsaved() {
    const { editor } = this
    if (this.sent || !editor.editor || editor.value === this.abandoned) return false
    if (this.edits) return "refused" in this.element.dataset || (opened.has(editor) && editor.value !== opened.get(editor))
    return !editor.isBlank || editor.value.includes("<action-text-attachment")
  }

  get waiting() { return Boolean(this.answer) }

  get problems() { return this.edits ? "Your changes to a comment are not saved." : "Your comment is not posted." }

  sending() { this.answer = new Promise(resolve => { this.done = resolve }) }

  answered(success) {
    this.sent = success
    this.answer = null
    this.done?.()
  }

  save() {}

  async settle() {
    await this.answer
    return !this.unsaved
  }

  // Only the text there is: written on, when the row stays after all, it asks again.
  abandon() { this.abandoned = this.editor.value }
}

const FORM = "form.comment-form"
const comments = new WeakMap() // form => its Comment

function commentIn(form) {
  if (!comments.has(form)) comments.set(form, new Comment(form))
  return comments.get(form)
}

// The comment forms on the page, each a guard for leaving.js.
export const commentsHere = () => [ ...document.querySelectorAll(FORM) ].map(commentIn)

// The answer may take the form out of the page, so the form is read from the submission.
document.addEventListener("turbo:submit-start", ({ detail }) => {
  const form = detail.formSubmission.formElement
  if (form.matches(FORM)) commentIn(form).sending()
})
document.addEventListener("turbo:submit-end", ({ detail }) => {
  const form = detail.formSubmission.formElement
  if (form.matches(FORM)) commentIn(form).answered(detail.success)
})
