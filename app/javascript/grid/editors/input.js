import { Editor, caretToEnd } from "grid/editors/base"
import { cellFor } from "grid/cells"
import { onTheClock } from "grid/cells/date"
import { instant } from "clock"

// One line of text, a web address, an email address, a phone number. The
// input is always type="text" (email and URL inputs refuse to place the
// caret, and the server checks the value anyway); inputmode still gives a
// phone the right keyboard.
export class TextEditor extends Editor {
  get inputMode() {
    return { url: "url", email: "email", phone: "tel" }[this.field.type] || "text"
  }

  build() {
    this.input = document.createElement("input")
    this.input.type = "text"
    this.input.inputMode = this.inputMode
    this.input.className = "grid-editor__input"
    this.input.autocomplete = "off"
    this.input.setAttribute("aria-label", this.field.name)
    this.input.value = this.initial ?? cellFor(this.field).input(this.value, this.field, this.ctx) ?? ""
    this.input.addEventListener("keydown", event => this.finishingKeys(event))
    this.element.append(this.input)
  }

  focus() {
    this.input.focus()
    if (this.initial === undefined) this.input.select()
    else caretToEnd(this.input)
  }

  read() {
    const text = this.input.value.trim()
    return { raw: text, value: text === "" ? null : text }
  }
}

// What a number may look like before it is sent: digits with an optional
// sign, point and exponent, commas only between thousands, and the field's
// symbol or a percent sign. The server's cast has the last word.
const NUMBER = /^[-+]?(?:(?:\d{1,3}(?:,\d{3})+|\d+)(?:\.\d*)?|\.\d+)(?:e[-+]?\d{1,6})?$/i

// The number a text is in this field, or undefined.
export function numberIn(text, field) {
  const digits = unwrap(text, field)
  return NUMBER.test(digits) ? Number(digits.replace(/,/g, "")) : undefined
}

function unwrap(text, field) {
  if (field.type === "percent") return text.replace(/\s*%$/, "")
  const symbol = field.type === "currency" ? (field.options?.symbol ?? "$") : ""
  if (!symbol) return text
  const sign = /^[-+]/.test(text) ? text[0] : ""
  const rest = sign ? text.slice(1).trim() : text
  if (rest.startsWith(symbol)) return sign + rest.slice(symbol.length).trim()
  if (rest.endsWith(symbol)) return sign + rest.slice(0, -symbol.length).trim()
  return text
}

export class NumberEditor extends TextEditor {
  build() {
    super.build()
    this.input.inputMode = "decimal"
    this.input.classList.add("grid-editor__input--number")
  }

  read() {
    const text = this.input.value.trim()
    if (text === "") return { raw: "", value: null }
    const value = numberIn(text, this.field)
    if (value === undefined) return { problem: `${this.field.name} is not a number: write it like 1234.5 or 1,234.5.` }
    return { raw: text, value }
  }
}

// The browser's own date (or date and time) input. Times are
// on the workspace's clock; one left as it was keeps its exact moment.
export class DateEditor extends TextEditor {
  get withTime() {
    return this.field.options?.include_time === true
  }

  build() {
    super.build()
    this.input.type = this.withTime ? "datetime-local" : "date"
    if (this.withTime) this.input.step = "1"
    const value = onTheClock(this.value)
    this.input.value = this.withTime && value.length === 10 ? `${value}T00:00:00` : value
    this.built = this.input.value
  }

  focus() {
    this.input.focus()
  }

  read() {
    const text = this.input.value
    if (text === "") return { raw: "", value: null }
    if (!this.withTime) return { raw: text, value: text }
    if (text === this.built && this.value) return { raw: this.value, value: this.value }
    const moment = instant(text.length === 16 ? `${text}:00` : text)
    if (!moment) return { problem: `${this.field.name} must be a date and time.` }
    return { raw: moment, value: moment }
  }
}
