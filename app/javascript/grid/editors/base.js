// What every editor shares: a box over the cell, keys that finish it, and a
// line for a problem found before anything is sent.
//
// An editor is made with { layer, box, field, value, initial, ctx, onDone }
// and calls onDone once: { commit: true, raw, value, move } or { commit: false }.
// after: a change to the cell that the server has not answered yet (grid/saving).
// raw is what is sent to the server; value is what the cell shows until the
// server answers. move is "down", "right", "left" or null.
// Puts the caret after the text. Not every input type allows it (date and
// number inputs throw), and a caret is never worth failing an edit for.
export function caretToEnd(input) {
  try {
    input.setSelectionRange(input.value.length, input.value.length)
  } catch {
    // the input keeps the caret where the browser put it
  }
}

export class Editor {
  constructor({ layer, box, field, value, after, initial, ctx, onDone }) {
    this.field = field
    this.value = value
    this.after = after
    this.initial = initial
    this.ctx = ctx
    this.onDone = onDone
    this.touched = initial !== undefined // typed or picked in, whatever the value came to
    this.element = document.createElement("div")
    this.element.addEventListener("input", () => { this.touched = true })
    this.element.className = "grid-editor"
    Object.assign(this.element.style, { top: `${box.top}px`, left: `${box.left}px`, minWidth: `${box.width}px`, minHeight: `${box.height}px` })
    this.element.addEventListener("keydown", event => event.stopPropagation())
    // Focus leaving the editor saves it, unless it comes straight back (an
    // editor that redraws itself moves focus inside it again at once).
    this.element.addEventListener("focusout", event => {
      if (this.element.contains(event.relatedTarget)) return
      setTimeout(() => {
        if (!this.done && this.element.isConnected && !this.element.contains(document.activeElement)) this.leave()
      })
    })
    this.build()
    layer.append(this.element)
  }

  // Clicking away saves, like a spreadsheet.
  leave() {
    this.commit(null)
  }

  commit(move) {
    const answer = this.read()
    if (answer.problem) {
      this.problem(answer.problem)
      return false
    }
    this.finish({ commit: true, raw: answer.raw, value: answer.value, move })
    return true
  }

  cancel() {
    this.finish({ commit: false })
  }

  finish(result) {
    if (this.done) return
    this.done = true
    this.onDone(result)
  }

  problem(text) {
    if (!this.note) {
      this.note = document.createElement("p")
      this.note.className = "grid-editor__problem"
      this.note.setAttribute("role", "alert")
      this.element.append(this.note)
    }
    this.note.textContent = text
  }

  // Enter saves and moves down, Tab right (Shift+Tab left), Escape cancels.
  finishingKeys(event, { enter = true } = {}) {
    if (event.key === "Escape") {
      event.preventDefault()
      this.cancel()
    } else if (event.key === "Tab") {
      event.preventDefault()
      this.commit(event.shiftKey ? "left" : "right")
    } else if (enter && event.key === "Enter" && !event.shiftKey) {
      event.preventDefault()
      this.commit("down")
    }
  }

  // What the member has typed or chosen so far, as text, to give back when
  // the edit cannot be saved.
  typed() {
    return this.input?.value ?? ""
  }

  // Moves the box to a column's new place.
  place(left, width) {
    Object.assign(this.element.style, { left: `${left}px`, minWidth: `${width}px` })
  }

  destroy() {
    this.done = true
    this.element.remove()
  }
}
