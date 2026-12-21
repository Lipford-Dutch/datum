import { element } from "grid/menu"

// Find in this table: the bar in the toolbar (mixed into Toolbar).
export const findBar = {
  findControl() {
    if (!this.grid.findOpen) {
      return element("button", {
        type: "button", className: "button grid-toolbar__button",
        text: "Find", title: "Find in this table (Ctrl+F)",
        onclick: () => this.grid.openFind()
      })
    }
    if (!this.findBar) {
      const input = element("input", {
        type: "search", className: "input grid-find__input",
        placeholder: "Find in this table…", "aria-label": "Find in this table"
      })
      const count = element("span", { className: "label muted grid-find__count", role: "status" })
      const close = element("button", {
        type: "button", className: "button button--quiet grid-find__close",
        text: "Close", "aria-label": "Close find", onclick: () => this.grid.closeFind()
      })
      input.addEventListener("input", () => {
        clearTimeout(this.grid.findTimer)
        this.grid.findTimer = setTimeout(() => this.grid.setFind(input.value), 150)
      })
      input.addEventListener("keydown", event => {
        if (event.key === "Escape") {
          event.preventDefault()
          this.grid.closeFind()
        } else if (event.key === "Enter") {
          event.preventDefault()
          clearTimeout(this.grid.findTimer)
          this.grid.setFind(input.value)
          if (this.grid.display?.count > 0) this.grid.moveTo(0, 0)
        }
      })
      this.findInput = input
      this.findCount = count
      this.findBar = element("div", { className: "grid-find", role: "search", "aria-label": "Find in this table" }, input, count, close)
    }
    this.updateFindCount()
    return this.findBar
  },

  focusFind() {
    if (!this.findInput) return
    if (this.findInput.value !== this.grid.findQuery && !document.activeElement?.isSameNode(this.findInput)) {
      this.findInput.value = this.grid.findQuery
    }
    this.findInput.focus()
    this.findInput.select()
  },

  updateFindCount() {
    if (!this.findCount) return
    if (!this.grid.findQuery) {
      this.findCount.textContent = ""
      return
    }
    const total = this.grid.source?.total ?? 0
    this.findCount.textContent = total === 0 ? "No matches" : (total === 1 ? "1 row" : `${total.toLocaleString()} rows`)
  }
}
