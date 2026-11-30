import { Controller } from "@hotwired/stimulus"

// The header's search box (M13). Typing asks for results after a short pause
// (debounced), in the search_results frame; the arrow keys move between the
// box and the results, Escape closes them, and / or Ctrl/Cmd+K focuses the
// box from anywhere (/ only when not typing somewhere else).
const PAUSE = 200

export default class extends Controller {
  static targets = [ "input", "result" ]
  static values = { url: String }

  disconnect() {
    clearTimeout(this.timer)
  }

  type() {
    clearTimeout(this.timer)
    this.timer = setTimeout(() => this.load(), PAUSE)
  }

  load() {
    const text = this.inputTarget.value.trim()
    const frame = this.frame
    if (!text) {
      frame.removeAttribute("src")
      frame.replaceChildren()
      return
    }
    const url = new URL(this.urlValue, window.location.href)
    url.searchParams.set("q", text)
    frame.src = url.toString()
  }

  keydown(event) {
    const results = this.resultTargets
    const at = results.indexOf(document.activeElement)
    if (event.key === "ArrowDown" && results.length) {
      event.preventDefault()
      results[Math.min(at + 1, results.length - 1)].focus()
    } else if (event.key === "ArrowUp" && at >= 0) {
      event.preventDefault()
      at === 0 ? this.inputTarget.focus() : results[at - 1].focus()
    } else if (event.key === "Escape") {
      this.close()
      this.inputTarget.focus()
    }
  }

  shortcut(event) {
    const command = (event.ctrlKey || event.metaKey) && event.key.toLowerCase() === "k"
    const slash = event.key === "/" && !event.ctrlKey && !event.metaKey && !event.altKey && !this.typing(event.target)
    if (!command && !slash) return

    event.preventDefault()
    this.inputTarget.focus()
    this.inputTarget.select()
  }

  clickOutside(event) {
    if (!this.element.contains(event.target)) this.close()
  }

  close() {
    clearTimeout(this.timer)
    this.frame.removeAttribute("src")
    this.frame.replaceChildren()
  }

  get frame() {
    return this.element.querySelector("#search_results")
  }

  typing(element) {
    return element instanceof HTMLInputElement || element instanceof HTMLTextAreaElement ||
      element instanceof HTMLSelectElement || element?.isContentEditable
  }
}
