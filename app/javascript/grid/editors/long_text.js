import { Editor } from "grid/editors/base"

// Text over several lines: the box grows with it. Shift+Enter starts a new
// line; Enter saves.
export class LongTextEditor extends Editor {
  build() {
    this.element.classList.add("grid-editor--long")
    this.input = document.createElement("textarea")
    this.input.className = "grid-editor__input"
    this.input.rows = 3
    this.input.setAttribute("aria-label", this.field.name)
    this.input.value = this.initial ?? this.value ?? ""
    this.input.addEventListener("keydown", event => this.finishingKeys(event))
    this.input.addEventListener("input", () => this.grow())
    this.element.append(this.input)
  }

  grow() {
    this.input.style.height = "auto"
    this.input.style.height = `${Math.min(this.input.scrollHeight + 2, 320)}px`
  }

  focus() {
    this.input.focus()
    this.input.setSelectionRange(this.input.value.length, this.input.value.length)
    this.grow()
  }

  read() {
    const text = this.input.value.replace(/\r\n/g, "\n").trim()
    return { raw: text, value: text === "" ? null : text }
  }
}
