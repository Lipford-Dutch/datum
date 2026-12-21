import { Controller } from "@hotwired/stimulus"
import { Turbo } from "@hotwired/turbo-rails"
import { send } from "grid/api"
import { element } from "grid/menu"
import { confirm } from "confirm"
import { takeCarried } from "carry"
import { tooLarge } from "uploads"

// A row's page, and the same in a side panel: each field saves on its own,
// as a cell of the grid does, through the endpoint the grid writes with. A
// choice saves at once, text shortly after the typing stops, and what must
// be whole to be right (a number, an address, titles to link) when its field
// is left. One save at a time; a field names the value it started from, so
// one someone else changed first is not overwritten but asked about.
//
// After a save the row is read again and what changed is drawn: values as
// datum stored them, files, links, and formulas worked out. A field being
// typed in is left alone until it is left.
//
// Nothing is lost on the way out: leaving the page waits for the last save,
// and asks when something would not save. A side panel does the same before
// it closes (row_forms.js).
const SOON = 800 // ms after the last key
const TYPED = [ "text", "long_text" ] // saved while typing; other inputs when they are left

const keyOf = name => name?.match(/^values\[([^\]]+)\]/)?.[1]
const typingIn = input => input?.matches?.("textarea, input:not([type=checkbox]):not([type=file])") && !input.hasAttribute("data-adds")

export default class extends Controller {
  static targets = [ "note", "status", "field" ]
  static values = { row: String }

  connect() {
    this.element.rowForm = this
    this.dirty = new Map() // field key => which change of it, counted up
    this.held = new Map() // field key => why it did not save; it waits for the next change
    this.sent = new Map() // field key => the change on its way
    this.changes = 0
    this.expected = this.expectedIn(this.element)
    this.drawn = new Map(this.fieldTargets.map(field => [ field.dataset.key, field.outerHTML ]))
    this.beforeVisit = event => this.visiting(event)
    this.beforeUnload = event => this.unloading(event)
    document.addEventListener("turbo:before-visit", this.beforeVisit)
    window.addEventListener("beforeunload", this.beforeUnload)
    this.takeCarried()
    this.goToProblem()
  }

  disconnect() {
    document.removeEventListener("turbo:before-visit", this.beforeVisit)
    window.removeEventListener("beforeunload", this.beforeUnload)
    clearTimeout(this.timer)
    this.gone = true
    this.saveGoing()
  }

  // --- What the member changes ---

  input(event) {
    if (event.target.type === "file") return // its change says whether it is taken (files)
    const key = this.touched(event)
    if (key && TYPED.includes(event.target.closest("[data-key]").dataset.type) && !event.target.hasAttribute("data-adds")) this.soon()
  }

  change(event) {
    if (event.target.type === "file") return this.files(event)
    if (!this.touched(event)) return
    // A date's parts each change it as they are typed (a year is first 0002, then 0020): it waits to be whole.
    if (event.target.type.startsWith("date")) {
      if (/^$|^[1-9]/.test(event.target.value)) this.soon()
    } else this.save()
  }

  files(event) {
    const problem = tooLarge(event.target.files)
    if (problem) {
      const key = keyOf(event.target.name)
      event.target.value = ""
      return this.showProblem(key, problem)
    }
    if (this.touched(event)) this.save()
  }

  touched(event) {
    const key = keyOf(event.target.name)
    if (!key || !event.target.closest("[data-key]")) return null
    this.dirty.set(key, ++this.changes)
    this.held.delete(key)
    this.say("Not saved yet")
    return key
  }

  // Leaving a field: a date saves now, and what waited to be drawn is.
  left(event) {
    if (event.target.type?.startsWith("date") && this.dirty.size) this.save()
    if (this.stale && !this.dirty.size) this.refresh()
  }

  // Enter: what is typed saves now.
  submit(event) {
    event.preventDefault()
    this.save()
  }

  soon() {
    clearTimeout(this.timer)
    this.timer = setTimeout(() => this.save(), SOON)
  }

  // --- Saving ---

  save() {
    clearTimeout(this.timer)
    return (this.running ||= this.run().finally(() => { this.running = null }))
  }

  // Saves what is left and answers whether everything is saved.
  async settle() {
    await this.running
    this.held.clear()
    if (this.dirty.size) await this.save()
    return this.dirty.size === 0
  }

  // What is not saved is left behind (the member said so, or it goes along).
  abandon() {
    this.dirty.clear()
    this.held.clear()
  }

  get problems() {
    return [ ...this.held.values() ].join(" ")
  }

  async run() {
    let key
    while (!this.gone && (key = [ ...this.dirty.keys() ].find(each => !this.held.has(each)))) {
      const change = this.dirty.get(key)
      if (this.unfinished(key)) {
        this.held.set(key, "The date is not complete.")
        continue
      }
      this.say("Saving…")
      const adds = this.adding(key)
      const body = this.body(key)
      this.sent.set(key, change)
      adds.forEach(input => { input.disabled = true })
      const answer = await send("PATCH", `/pages/${this.rowValue}/values`, body)
      adds.forEach(input => { input.disabled = false })
      this.sent.delete(key)
      if (answer.ok) {
        adds.forEach(input => { input.value = "" })
        if (this.dirty.get(key) === change) this.dirty.delete(key)
        this.clearProblem(key)
        this.entitle(answer.data.row?.title)
        await this.refresh(key)
      } else {
        this.held.set(key, answer.errors.join(" "))
        this.showProblem(key, answer.errors.join(" "), answer.status === 409)
      }
    }
    if (this.gone) return
    this.say(this.held.size ? `Not saved: ${this.names(this.held)}` : "Saved", this.held.size > 0)
  }

  // Inputs whose value adds to the field rather than being it (new files,
  // rows to link by title): sent once, then emptied.
  adding(key) {
    return [ ...this.field(key)?.querySelectorAll("input[type=file], [data-adds]") || [] ]
  }

  // A date with parts still to type: saved as it stands, it would be emptied.
  unfinished(key) {
    return [ ...this.field(key)?.querySelectorAll("input") || [] ].some(input => input.validity.badInput)
  }

  body(key) {
    const form = new FormData()
    for (const [ name, value ] of new FormData(this.element)) {
      if (keyOf(name) === key && !(value instanceof File && value.size === 0 && value.name === "")) form.append(name, value)
    }
    if (this.expected) form.append("expected", JSON.stringify({ [key]: this.expected[key] ?? null }))
    return form
  }

  // The last chance, as the page goes: sent without waiting for the answer.
  saveGoing() {
    for (const key of this.dirty.keys()) {
      if (this.held.has(key) || this.sent.get(key) === this.dirty.get(key)) continue
      fetch(`/pages/${this.rowValue}/values`, {
        method: "PATCH", body: this.body(key), keepalive: true, credentials: "same-origin",
        headers: { Accept: "application/json", "X-CSRF-Token": document.querySelector('meta[name="csrf-token"]')?.content }
      }).catch(() => {})
    }
    this.dirty.clear()
  }

  // --- Leaving the page ---

  async visiting(event) {
    if (!this.dirty.size) return
    event.preventDefault()
    const url = event.detail.url
    if (await this.settle() || await confirm(`Leave without saving? ${this.problems}`, { action: "Leave" })) {
      this.abandon()
      Turbo.visit(url)
    }
  }

  unloading(event) {
    if (!this.dirty.size) return
    this.save()
    event.preventDefault()
  }

  // --- Reading the row again ---

  // saved: the field just saved, drawn again whatever it shows.
  async refresh(saved = null) {
    this.stale = false
    const fresh = await this.read()
    if (this.gone) return
    if (!fresh) {
      this.expected = null // not known now: the next save takes the last word
      return
    }
    const expected = this.expectedIn(fresh)
    this.expected ||= {}
    for (const now of fresh.querySelectorAll("[data-row-form-target~=field]")) {
      const key = now.dataset.key
      const shown = this.field(key)
      if (key === saved || !this.dirty.has(key)) this.expected[key] = expected[key]
      if (!shown || this.dirty.has(key)) continue
      // A problem said beside a field (a file too large) stays until the member changes that field (#106).
      if (key !== saved && shown.querySelector(".form-card__problem")) continue
      if (now.outerHTML === this.drawn.get(key) && key !== saved) continue
      const focused = shown.contains(document.activeElement) ? document.activeElement : null
      if (typingIn(focused) || document.querySelector(".popup")) {
        this.stale = true
        continue
      }
      this.drawn.set(key, now.outerHTML)
      const place = document.importNode(now, true)
      shown.replaceWith(place)
      if (focused?.id) place.querySelector(`#${CSS.escape(focused.id)}`)?.focus({ preventScroll: true })
    }
  }

  async read() {
    try {
      const response = await fetch(`/pages/${this.rowValue}`, { headers: { Accept: "text/html", "Turbo-Frame": "row_panel" }, credentials: "same-origin" })
      if (!response.ok) return null
      return new DOMParser().parseFromString(await response.text(), "text/html").querySelector("form#row_values")
    } catch {
      return null
    }
  }

  expectedIn(form) {
    try { return JSON.parse(form.querySelector("input[name=expected]").value) } catch { return {} }
  }

  // The panel's own name for the row follows its title.
  entitle(title) {
    const heading = this.element.closest(".row-panel")?.querySelector(".row-panel__title")
    if (heading && title !== undefined) heading.textContent = title || "Untitled"
  }

  // --- Saying how it went ---

  field(key) {
    return this.fieldTargets.find(field => field.dataset.key === key)
  }

  say(text, problem = false) {
    this.statusTarget.textContent = text
    this.statusTarget.classList.toggle("save-status--problem", problem)
  }

  names(held) {
    return [ ...held.keys() ].map(key => {
      const field = this.field(key)
      return field?.querySelector(".row-value__label")?.textContent.trim() || field?.querySelector("input")?.getAttribute("aria-label") || ""
    }).join(", ")
  }

  // Why a field did not save, beside it. Someone else having changed it
  // first leaves the member a choice: their own value, or the other's.
  showProblem(key, text, clash = false) {
    this.clearProblem(key)
    const field = this.field(key)
    if (!field) return
    const line = element("div", { id: `problem_${key}`, className: "form-card__problem" }, element("span", { text }))
    if (clash) {
      line.append(" ", element("button", { type: "button", className: "button button--quiet", text: "Keep mine", onclick: () => this.keepMine(key) }),
        element("button", { type: "button", className: "button button--quiet", text: "Use theirs", onclick: () => this.useTheirs(key) }))
    }
    field.append(line)
    field.querySelectorAll("input:not([type=hidden]), select, textarea").forEach(input => {
      input.setAttribute("aria-invalid", "true")
      input.setAttribute("aria-describedby", line.id)
    })
    this.drawn.delete(key)
  }

  clearProblem(key) {
    const field = this.field(key)
    field?.querySelectorAll(".form-card__problem").forEach(line => line.remove())
    field?.querySelectorAll("[aria-invalid]").forEach(input => {
      input.removeAttribute("aria-invalid")
      input.removeAttribute("aria-describedby")
    })
  }

  async keepMine(key) {
    const fresh = await this.read()
    if (fresh) this.expected = { ...this.expected, [key]: this.expectedIn(fresh)[key] }
    this.held.delete(key)
    this.save()
  }

  async useTheirs(key) {
    this.dirty.delete(key)
    this.held.delete(key)
    this.clearProblem(key)
    await this.refresh(key)
    this.say("")
  }

  // --- Arriving ---

  // Text carried from a side panel that could not be saved there.
  takeCarried() {
    const carried = takeCarried(this.element, this.rowValue)
    if (!carried) return
    this.noteTarget.hidden = false
    this.noteTarget.textContent = "Your changes from before are here." +
      (carried.files ? " Files you chose there were not carried: choose them again." : "")
    carried.ids.forEach(id => {
      const key = keyOf(this.element.querySelector(`#${CSS.escape(id)}`)?.name)
      if (key) this.dirty.set(key, ++this.changes)
    })
    this.save()
  }

  goToProblem() {
    const problem = this.element.querySelector("[aria-invalid=true]")
    if (problem) {
      problem.scrollIntoView({ block: "center" })
      problem.focus({ preventScroll: true })
    }
  }
}
