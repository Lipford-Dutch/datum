import { Controller } from "@hotwired/stimulus"

// Inserting a view into a page body (M8). The dialog lists the tables the
// member may view, then a table's views (a Turbo Frame, read fresh each time
// it opens); choosing a view puts an Action Text attachment that refers to it
// at the editor's caret. The body stores only that reference; the card is
// how the editor shows it.
export default class extends Controller {
  static targets = [ "dialog", "frame", "editor" ]

  open() {
    this.frameTarget.src = this.frameTarget.dataset.src
    this.dialogTarget.showModal()
  }

  close() {
    this.dialogTarget.close()
  }

  insert(event) {
    const button = event.currentTarget
    const card = button.parentElement.querySelector("template")?.innerHTML.trim() || button.textContent
    const attachment = document.createElement("action-text-attachment")
    attachment.setAttribute("sgid", button.dataset.sgid)
    attachment.setAttribute("content-type", button.dataset.contentType)
    attachment.setAttribute("content", JSON.stringify(card))
    this.close()
    this.editorTarget.focus()
    this.editorTarget.contents.insertHtml(attachment.outerHTML)
  }
}
