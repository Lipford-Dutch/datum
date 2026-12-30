import { Editor } from "grid/editors/base"
import { filesOf } from "grid/cells/attachment"
import { tooLarge } from "uploads"

// A small panel over the cell: the row's files in this field, each with a
// Remove button, and a way to add more. Each change saves at once; Escape
// or Close shuts the panel.
export class AttachmentEditor extends Editor {
  build() {
    this.element.classList.add("grid-editor--files")
    this.element.setAttribute("role", "dialog")
    this.element.setAttribute("aria-label", `Files in ${this.field.name}`)
    this.element.addEventListener("keydown", event => {
      if (event.key === "Escape") {
        event.preventDefault()
        this.cancel()
      }
    })
    this.render()
  }

  render() {
    const files = filesOf(this.value, this.ctx.rowOf())
    const list = document.createElement("ul")
    list.className = "grid-editor__files"
    files.forEach(file => {
      const li = document.createElement("li")
      const link = document.createElement("a")
      link.href = file.url || "#"
      link.textContent = file.name
      link.target = "_blank"
      link.rel = "noopener"
      const remove = document.createElement("button")
      remove.type = "button"
      remove.className = "button button--quiet"
      remove.textContent = "Remove"
      remove.setAttribute("aria-label", `Remove ${file.name}`)
      remove.addEventListener("click", () => this.save({ remove: [ file.id ] }))
      li.append(link, remove)
      list.append(li)
    })
    if (files.length === 0) {
      const li = document.createElement("li")
      li.className = "muted"
      li.textContent = "No files yet."
      list.append(li)
    }

    const label = document.createElement("label")
    label.className = "button"
    label.textContent = "Add files"
    const input = document.createElement("input")
    input.type = "file"
    input.multiple = true
    input.className = "visually-hidden"
    input.addEventListener("change", () => input.files.length && this.save({ add: [ ...input.files ] }))
    label.append(input)

    const close = document.createElement("button")
    close.type = "button"
    close.className = "button button--quiet"
    close.textContent = "Close"
    close.addEventListener("click", () => this.cancel())

    const actions = document.createElement("div")
    actions.className = "grid-editor__actions"
    actions.append(label, close)
    this.element.replaceChildren(list, actions)
    if (this.note) this.element.append(this.note)
    this.first = list.querySelector("a, button") || input
  }

  focus() {
    (this.first || this.element).focus()
  }

  async save(ops) {
    const problem = tooLarge(ops.add || [])
    if (problem) return this.status(problem)
    this.status("Saving…")
    const answer = await this.ctx.saveFiles(this.field, ops)
    if (this.done) return
    if (answer.ok) {
      this.value = answer.value
      this.note = null
      this.render()
      this.focus()
    } else {
      this.status(answer.error)
    }
  }

  status(text) {
    this.problem(text)
  }

  typed() {
    return ""
  }

  // Changes were saved as they were made; leaving only closes the panel.
  leave() {
    this.cancel()
  }

  read() {
    return { raw: this.value, value: this.value }
  }
}
