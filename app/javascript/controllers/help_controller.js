import { Controller } from "@hotwired/stimulus"

// Help's keyboard shortcuts sheet (#100): opened from the account menu, or
// with "?" when nothing is being typed (a field, the page editor, a grid
// cell); Escape closes it, as it does any <dialog>. On a Mac its keys read
// as a Mac's (ShortcutsHelper marks them), and focus goes back afterwards
// to what opened it: the account menu's button when the menu was closed.
const MAC = /Mac|iPhone|iPad/.test(navigator.platform)
const TYPING = "input, textarea, select, [contenteditable]:not([contenteditable='false']), lexxy-editor, trix-editor"

export default class extends Controller {
  static targets = [ "sheet" ]

  sheetTargetConnected(sheet) {
    if (MAC) {
      sheet.querySelectorAll("[data-mac]").forEach(key => { key.textContent = key.dataset.mac })
      sheet.querySelectorAll("[data-not-mac]").forEach(combo => { combo.hidden = true })
    }
    sheet.addEventListener("close", () => this.returnFocus())
  }

  open() {
    if (!this.hasSheetTarget || this.sheetTarget.open) return
    const from = document.activeElement
    const menu = from?.closest?.("details")
    if (menu) menu.open = false
    this.opener = menu ? menu.querySelector("summary") : from
    this.sheetTarget.showModal()
  }

  close() {
    if (this.hasSheetTarget) this.sheetTarget.close()
  }

  key(event) {
    if (event.key !== "?" || !this.hasSheetTarget || event.defaultPrevented || event.ctrlKey || event.metaKey || event.altKey) return
    if (event.target?.closest?.(TYPING) || document.querySelector("dialog[open]")) return
    event.preventDefault()
    this.open()
  }

  returnFocus() {
    if (this.opener?.isConnected) this.opener.focus()
    this.opener = null
  }
}
