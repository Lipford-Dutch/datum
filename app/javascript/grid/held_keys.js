import { cellFor } from "grid/cells"
import { fromTsv } from "grid/tsv"

// How long keys are held for a row that has not come, and for a word an
// input method has not finished when it has.
const HOLD_FOR = 5000

export const AFTER = "Not saved: this was typed after you left the new row, before it was there."
const SEVERAL = "Several lines were pasted before the new row was there. Paste them again."
const TOO_MANY = "Not saved: these pasted values are past the last field."

// What is typed while a new row is on its way. The focus is in a text box
// out of sight beside the grid, so no key reaches a cell (and an input
// method, Backspace and a paste work as in any text box). The keys that move
// in the grid do so in the new row only: Tab, Left, Right, Home and End to
// another of its fields; Enter, Up, Down, and Tab past either end leave it,
// and nothing typed after that is taken for it. Shift+Enter adds one more row
// below. The grid (row_actions.js) puts it all in the rows once they are
// there.
//
// rows: the rows being typed, the first being the one on its way. Each has
// values ({ field key => { text, pasted } }), the field typed in now, whether
// that is open for typing (editing), and once it was left, done: which way
// ({ step: lines, to: "first" or "last" field }). lost: what has no row to go
// to, [{ sentence, text }].
export class HeldKeys {
  constructor(grid, { field, edit }) {
    this.grid = grid
    this.rows = [ this.row(field, edit) ]
    this.lost = []
    this.box = document.createElement("textarea")
    this.box.className = "visually-hidden"
    this.box.tabIndex = -1
    this.box.autocomplete = "off"
    this.box.setAttribute("aria-label", "New row")
    this.box.addEventListener("keydown", event => { this.key(event); this.show() })
    this.box.addEventListener("paste", event => { this.paste(event); this.show() })
    this.box.addEventListener("input", () => this.show())
    this.box.addEventListener("compositionstart", () => { this.composing = new Promise(resolve => { this.composed = resolve }) })
    this.box.addEventListener("compositionend", () => this.wordEnded())
    // Another cell or another part of the page was chosen: it keeps the
    // focus, and what was typed so far still goes to the new row. (Another
    // window in front leaves the box the active element.)
    this.box.addEventListener("blur", () => { if (document.activeElement !== this.box) this.leave() })
    grid.viewport.after(this.box)
    this.box.focus({ preventScroll: true })
    this.wait()
  }

  row(field, editing = false) {
    return { field, editing, values: {}, done: null }
  }

  // The row being typed in.
  get last() {
    return this.rows.at(-1)
  }

  get fields() {
    return this.grid.columns.list.map(column => column.field)
  }

  get place() {
    return this.fields.findIndex(field => field.key === this.last.field.key)
  }

  // What was typed for the row being typed in, in the order of its fields.
  get typed() {
    const { field, values, done } = this.last
    const texts = Object.fromEntries(Object.entries(values).map(([ key, { text } ]) => [ key, text ]))
    if (!done && this.box.value) texts[field.key] = this.box.value
    return this.fields.map(({ key }) => texts[key]?.trim()).filter(Boolean).join(" · ")
  }

  show() {
    this.grid.showTyped(this)
  }

  // Starts the time a row may take (again, for the next one).
  wait() {
    clearTimeout(this.timer)
    this.late = new Promise(resolve => { this.timer = setTimeout(() => resolve("late"), HOLD_FOR) })
  }

  // Waits for a word an input method is in the middle of, but not for ever.
  async word() {
    if (!this.composing) return
    let timer
    await Promise.race([ this.composing, new Promise(resolve => { timer = setTimeout(resolve, HOLD_FOR) }) ])
    clearTimeout(timer)
    this.unfinished = Boolean(this.composing)
  }

  wordEnded() {
    this.composing = null
    this.composed?.()
  }

  key(event) {
    if (event.isComposing || event.keyCode === 229) return
    const { last } = this
    const editor = cellFor(last.field).editor
    const still = !this.box.value && !last.editing // on the field, not typing in it
    const lines = this.box.value.includes("\n")
    const act = action => { event.preventDefault(); action() }

    switch (event.key) {
      case "Escape": return act(() => { this.box.value = ""; last.editing = false })
      case "Tab": return act(() => this.go(event.shiftKey ? -1 : 1, { leaves: true }))
      case "ArrowRight": return still && act(() => this.go(1))
      case "ArrowLeft": return still && act(() => this.go(-1))
      case "Home": return still && act(() => this.go(-Infinity))
      case "End": return still && act(() => this.go(Infinity))
      case "ArrowDown": case "PageDown": return lines || act(() => this.finish(1))
      case "ArrowUp": case "PageUp": return lines || act(() => this.finish(-1))
      case "F2": return act(() => { last.editing = true })
      case "Delete": case "Backspace": return still && act(() => { if (!last.done) last.values[last.field.key] = { text: "" } })
      case "Enter":
        // In a long text Shift+Enter is a new line, as in its editor.
        if (event.shiftKey && this.box.value && editor === "long_text") return
        return act(() => {
          if (event.repeat) return
          if (event.shiftKey) return this.another()
          if (editor === "toggle" && !last.done) this.box.value += " " // turns it over, as Space does
          else if (still && !last.done) last.editing = true // opens the cell
          else this.finish(1)
        })
    }
  }

  // The text in the box becomes the value of the field typed in.
  take() {
    const text = this.box.value
    this.box.value = ""
    if (text === "") return
    if (this.last.done) this.lost.push({ sentence: AFTER, text })
    else this.last.values[this.last.field.key] = { text }
  }

  finish(step, to = null) {
    this.take()
    this.last.done ||= { step, to }
  }

  // To another field of the row. leaves: past the first or the last one the
  // row is left, as Tab does in the grid.
  go(step, { leaves = false } = {}) {
    const { fields, last } = this
    const to = this.place + step
    if (leaves && (to < 0 || to >= fields.length)) return this.finish(Math.sign(step), step < 0 ? "last" : "first")

    this.take()
    if (last.done) return
    last.field = fields[Math.max(0, Math.min(to, fields.length - 1))]
    last.editing = false
  }

  another() {
    this.finish(1)
    this.rows.push(this.row(this.last.field))
  }

  // One line pasted into a cell that is not being typed in fills the fields
  // from it on, as in the grid. Several would go on down over the rows below.
  paste(event) {
    const text = event.clipboardData.getData("text/plain")
    if (this.box.value || this.last.editing || !text) return
    event.preventDefault()
    const [ line, ...more ] = fromTsv(text)
    if (more.length) return this.lost.push({ sentence: SEVERAL, text })
    if (this.last.done) return this.lost.push({ sentence: AFTER, text })
    const fields = this.fields.slice(this.place)
    line.slice(0, fields.length).forEach((value, k) => { this.last.values[fields[k].key] = { text: value, pasted: true } })
    if (line.length > fields.length) this.lost.push({ sentence: TOO_MANY, text: line.slice(fields.length).join("\t") })
  }

  // The box goes; what is in it is taken with the rest.
  leave() {
    if (this.left) return
    this.left = true
    this.take()
    this.close()
  }

  close() {
    this.left = true
    clearTimeout(this.timer)
    this.wordEnded()
    this.box.remove()
  }

  // Everything typed and not yet in a row, to give back: a line for each row.
  takeAll() {
    this.take()
    const lines = this.rows.map(row => Object.values(row.values).map(({ text }) => text).join("\t"))
    const all = lines.concat(this.lost.map(({ text }) => text)).filter(text => text.trim()).join("\n")
    this.rows = []
    this.lost = []
    return all
  }
}
