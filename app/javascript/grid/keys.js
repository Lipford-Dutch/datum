
// Keys and the pointer, mixed into Grid: the ARIA grid pattern's moves,
// editing, menus, and selecting a range by dragging.
export default {
  key(event) {
    if (!this.display || this.editor || event.defaultPrevented) return
    if (event.isComposing || event.keyCode === 229) return // an input method has the keys (see textIn)
    const { r, c } = this.active
    const lastLine = this.display.count - 1
    const lastCol = this.columns.list.length - 1
    const mod = event.ctrlKey || event.metaKey
    const extend = event.shiftKey
    if (this.cancelFill && event.key === "Escape") {
      event.preventDefault()
      return this.cancelFill()
    }
    const key = event.key.toLowerCase()
    const redoY = event.ctrlKey && !event.metaKey && !extend && key === "y" && !/Mac/.test(navigator.platform)
    if (this.editable && mod && !event.altKey && (key === "z" || redoY) &&
        event.target.matches(".grid-cell, .grid-head__cell")) {
      event.preventDefault()
      return this.history.replay(extend || redoY)
    }
    // Ctrl+A (Cmd+A) selects every cell of the view, as a spreadsheet does;
    // a cell being edited keeps it for its own text (no key reaches here).
    if (mod && !event.altKey && !extend && key === "a" && lastLine >= 0 &&
        event.target.matches(".grid-cell, .grid-head__cell")) {
      event.preventDefault()
      this.anchor = { r: this.landing(lastLine, 1), c: lastCol }
      this.active = { r: this.landing(0, 1), c: 0 }
      return this.moveTo(this.active.r, 0, { extend: true })
    }
    const go = (line, col) => {
      event.preventDefault()
      this.moveTo(this.landing(line, line >= r ? 1 : -1), col, { extend })
    }

    switch (event.key) {
      case "ArrowDown": return go(r + 1, c)
      case "ArrowUp": return go(r - 1, c)
      case "ArrowRight": return go(r, c + 1)
      case "ArrowLeft": return go(r, c - 1)
      case "PageDown": return go(Math.min(lastLine, r + this.page), c)
      case "PageUp": return go(Math.max(r === -1 ? -1 : 0, r - this.page), c)
      case "Home": return mod ? go(0, 0) : go(r, 0)
      case "End": return mod ? go(lastLine, lastCol) : go(r, lastCol)
      case "Tab": return this.tab(event)
      case "Escape":
        if (this.closeProblem() || this.anchor.r !== r || this.anchor.c !== c) {
          event.preventDefault()
          this.moveTo(r, c)
        }
        return
    }
    if (r === -1) return this.headerKey(event)
    if (this.display.item(r).group) {
      if (event.key === "Enter" || event.key === " ") {
        event.preventDefault()
        this.toggleGroup(this.display.item(r).group)
      }
      return
    }
    if (this.display.item(r).groupFooter) return
    if (mod && event.key === "Enter") {
      event.preventDefault()
      const row = this.rowAt(r)
      if (row) this.openRow(row.id)
    } else if (event.key === "Enter" && extend) {
      event.preventDefault()
      if (this.editable) this.insertBelow()
    } else if (event.key === "Enter" || event.key === "F2") {
      event.preventDefault()
      this.startEdit()
    } else if (event.key === " " && this.isToggle()) {
      event.preventDefault()
      this.toggle()
    } else if (event.key === "Delete" || event.key === "Backspace") {
      event.preventDefault()
      this.clearSelection()
    } else if (event.key === "ContextMenu" || (event.key === "F10" && extend)) {
      event.preventDefault()
      this.rowMenu(r)
    } else if (event.key.length === 1 && !mod && !event.altKey) {
      // Decided before anything opens, so the key is typed exactly once.
      const typing = this.typing()
      if (typing === "initial") {
        event.preventDefault()
        this.startEdit(event.key)
      } else if (typing === "native") {
        this.startEdit()
      }
    }
  },

  // Tab moves right and wraps to the next row; at either end it leaves the grid.

  tab(event) {
    const { r, c } = this.active
    const lastCol = this.columns.list.length - 1
    const back = event.shiftKey
    let line = r, col = c + (back ? -1 : 1)
    if (col > lastCol) { line = r + 1; col = 0 }
    if (col < 0) { line = r - 1; col = lastCol }
    if (r === -1 || line < 0 || line >= this.display.count) return
    event.preventDefault()
    this.moveTo(this.landing(line, back ? -1 : 1), col)
  },

  // A group's summary line has no cell to stand on, as the summary row
  // under the grid has none: a move onto one goes on past it in the way it
  // was going, or back from it at the end of the grid.
  landing(line, step) {
    const footer = at => at >= 0 && at < this.display.count && this.display.item(at).groupFooter
    while (footer(line)) line += step
    if (line >= this.display.count) {
      line = this.display.count - 1
      while (footer(line)) line -= 1
    }
    return line
  },

  pointerDown(event) {
    if (event.button !== 0 || this.editor?.element.contains(event.target)) return
    if (event.target.closest(".grid-fill-handle")) return this.dragFill(event)
    const open = event.target.closest("[data-open]")
    if (open) {
      event.preventDefault()
      return this.openRow(Number(open.dataset.open))
    }
    if (event.target.closest("[data-link]")) return // opened by the click (followLink)
    if (event.target.closest("[data-grip]")) return this.dragRow(event)
    if (event.target.closest(".grid-summary")) return
    if (event.target.closest(".grid-row--head")) return this.headerPointer(event)
    const cell = event.target.closest("[data-c]")
    const line = Number(cell?.closest("[data-line]")?.dataset.line)
    if (!cell || Number.isNaN(line)) return

    if (this.editor) this.editor.leave()
    event.preventDefault()
    if (cell.dataset.group) {
      this.moveTo(line, 0)
      return this.toggleGroup(this.display.item(line).group)
    }
    const c = Number(cell.dataset.c)
    const wasActive = this.active.r === line && this.active.c === c
    this.moveTo(line, c, { extend: event.shiftKey })
    if (wasActive && this.isToggle() && event.target.closest(".grid-check")) this.toggle()
    else if (wasActive && !event.shiftKey) this.explainError() // a second tap on an error says why

    // Dragging over cells selects a range.
    const move = over => {
      const target = document.elementFromPoint(over.clientX, over.clientY)?.closest?.("[data-c]")
      const overLine = Number(target?.closest("[data-line]")?.dataset.line)
      if (!target || Number.isNaN(overLine) || target.dataset.group) return
      if (overLine !== this.active.r || Number(target.dataset.c) !== this.active.c) this.moveTo(overLine, Number(target.dataset.c), { extend: true })
    }
    const up = () => {
      document.removeEventListener("pointermove", move)
      document.removeEventListener("pointerup", up)
    }
    document.addEventListener("pointermove", move)
    document.addEventListener("pointerup", up)
  },

  doubleClick(event) {
    const cell = event.target.closest("[data-c]")
    if (cell && cell.closest("[data-line]") && !cell.dataset.group && !this.isToggle()) this.startEdit()
  },

  contextMenu(event) {
    const line = Number(event.target.closest("[data-line]")?.dataset.line)
    if (event.target.closest(".grid-row--head")) {
      event.preventDefault()
      const cell = event.target.closest("[data-c]")
      if (cell) this.headerMenu(Number(cell.dataset.c), { x: event.clientX, y: event.clientY })
    } else if (!Number.isNaN(line) && !this.display.item(line).group && !this.display.item(line).groupFooter) {
      event.preventDefault()
      const cell = event.target.closest("[data-c]")
      if (!this.selected(line, Number(cell?.dataset.c))) this.moveTo(line, Number(cell?.dataset.c || 0))
      this.rowMenu(line, { x: event.clientX, y: event.clientY })
    }
  }
}
