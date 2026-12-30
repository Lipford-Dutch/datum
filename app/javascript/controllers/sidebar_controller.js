import { Controller } from "@hotwired/stimulus"
import { narrow } from "phone"
import { takeBackGesture } from "history_guard"

// In a narrow window the sidebar sits behind a button. Open, it holds the focus: the
// rest of the page is inert and Tab goes round the button and the sidebar.
// It closes on Escape, on the button, on a tap outside it, on choosing a
// page and on the back gesture: opening it adds a history entry, which the back gesture takes
// away without Turbo seeing it (history_guard.js), and a page chosen takes
// its place. Focus goes back to the button.
export default class extends Controller {
  static targets = [ "toggle", "panel", "outside" ]
  static classes = [ "open" ]

  connect() {
    this.trap = this.trap.bind(this)
    this.chose = this.chose.bind(this)
    this.tapped = this.tapped.bind(this)
    this.resized = () => { if (!this.media.matches) this.close({ refocus: false }) }
    this.media = narrow()
    this.media.addEventListener("change", this.resized)
    window.addEventListener("keydown", this.trap)
    this.element.addEventListener("click", this.chose)
    document.addEventListener("pointerdown", this.tapped, true)
    this.release = takeBackGesture(() => this.popped())
  }

  disconnect() {
    this.media.removeEventListener("change", this.resized)
    window.removeEventListener("keydown", this.trap)
    this.element.removeEventListener("click", this.chose)
    document.removeEventListener("pointerdown", this.tapped, true)
    this.release()
    // Leaving the page with the sidebar open: its entry stays, as a plain step back.
    this.entry = false
  }

  get isOpen() {
    return this.element.classList.contains(this.openClass)
  }

  toggle() {
    this.isOpen ? this.close() : this.open()
  }

  open() {
    if (this.isOpen) return
    this.show(true)
    history.pushState({ sidebar: true }, "", location.href)
    this.entry = true
    this.focusFirst()
  }

  // The panel itself holds the focus until the page tree has come.
  focusFirst() {
    const first = this.panelTarget.querySelector('[role="treeitem"][tabindex="0"], a[href], button, [tabindex="0"]')
    ;(first || this.panelTarget).focus()
  }

  loaded() {
    if (this.isOpen && document.activeElement === this.panelTarget) this.focusFirst()
  }

  // Escape, the button, or the window grown past a phone's width.
  close({ refocus = true } = {}) {
    if (!this.isOpen) return
    this.show(false)
    this.leaveEntry()
    if (refocus) this.toggleTarget.focus()
  }

  // A tap on the page beside the open sidebar closes it (and does nothing else).
  tapped(event) {
    if (!this.isOpen || this.panelTarget.contains(event.target) || this.toggleTarget.contains(event.target)) return
    event.preventDefault()
    this.close()
  }

  // Tab and Shift+Tab go round the button and the sidebar's controls.
  trap(event) {
    if (event.key !== "Tab" || !this.isOpen) return
    const stops = [ this.toggleTarget, ...this.panelTarget.querySelectorAll('a[href]:not([tabindex="-1"]), button:not([tabindex="-1"]):not(:disabled), [tabindex="0"]') ]
      .filter(element => element.getClientRects().length > 0)
    const at = stops.indexOf(document.activeElement)
    const next = at < 0 ? stops[0] : stops[(at + (event.shiftKey ? -1 : 1) + stops.length) % stops.length]
    event.preventDefault()
    next.focus()
  }

  // A step back in history: ours to take when it closes the sidebar (the
  // back gesture) or is the step leaveEntry made. Answers whether it took it.
  popped() {
    if (this.ignoreNextPop) {
      this.ignoreNextPop = false
      return true
    }
    if (!this.entry) return false
    this.entry = false
    this.show(false)
    this.toggleTarget.focus()
    return true
  }

  // Choosing a page in the sidebar: the visit takes the place of the
  // sidebar's history entry, so one step back is the page before.
  chose(event) {
    const link = event.target.closest("a[href]")
    if (!this.isOpen || !link || !this.panelTarget.contains(link) || event.defaultPrevented ||
        event.metaKey || event.ctrlKey || event.shiftKey) return
    if (this.entry) link.dataset.turboAction = "replace"
    this.entry = false
    this.show(false)
    setTimeout(() => delete link.dataset.turboAction) // after Turbo has read it
  }

  // Closed another way: the entry the sidebar added goes.
  leaveEntry() {
    if (!this.entry) return
    this.entry = false
    this.ignoreNextPop = true
    history.back()
  }

  show(value) {
    this.element.classList.toggle(this.openClass, value)
    this.toggleTarget.setAttribute("aria-expanded", value)
    this.toggleTarget.setAttribute("aria-label", value ? "Hide pages" : "Show pages")
    this.outsideTargets.forEach(element => { element.inert = value })
  }
}
