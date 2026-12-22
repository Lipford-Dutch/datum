import { cellFor } from "grid/cells"
import { columnWindow } from "grid/columns"
import { BUFFER } from "grid/constants"
import { addressOf, VERB } from "web_address"

// Drawing, mixed into Grid: only the lines on screen (and BUFFER either
// side) are in the page. A line keeps its element and a row its cells while
// their layout holds, so focus and the browser's place are never lost.
export default {
  // Draws every line on screen again, in place.
  repaint() {
    const focused = this.viewport.contains(document.activeElement) && !this.editor
    for (const [ line, el ] of this.rendered) {
      if (this.display && line < this.display.count) {
        this.fill(el, line)
      } else {
        el.remove()
        this.rendered.delete(line)
      }
    }
    this.render()
    this.paintSelection()
    if (focused && !this.viewport.contains(document.activeElement)) this.focus()
  },

  render() {
    if (!this.display) return
    const count = this.display.count
    const top = this.viewport.scrollTop
    const height = this.viewport.clientHeight
    const first = Math.max(0, Math.floor(top / this.rowHeight) - BUFFER)
    const last = Math.min(count - 1, Math.ceil((top + height) / this.rowHeight) + BUFFER)
    const window = columnWindow(this.columns, this.viewport.scrollLeft, this.viewport.clientWidth)
    if (this.active.c >= window[1] && this.active.c < this.columns.list.length) window[1] = this.active.c + 1
    if (this.active.c >= this.columns.frozen && this.active.c < window[0]) window[0] = this.active.c
    const sideways = String(window) !== String(this.window)
    this.window = window
    if (sideways) {
      this.renderHead()
      this.renderSummary()
    }

    const keep = this.active.r >= 0 && this.active.r < count ? this.active.r : -1
    const spare = []
    for (const [line, el] of this.rendered) {
      if ((line < first || line > last) && line !== keep) {
        this.rendered.delete(line)
        spare.push(el)
      }
    }
    const lines = []
    for (let line = first; line <= last; line++) lines.push(line)
    if (keep >= 0 && (keep < first || keep > last)) lines.push(keep)
    for (const line of lines) {
      let el = this.rendered.get(line)
      if (el && !sideways && el.dataset.filled === "true") continue
      if (!el) {
        el = spare.pop() || this.newRow()
        this.rendered.set(line, el)
      }
      this.fill(el, line)
      this.paintLine(line, el)
      if (!el.parentNode) this.body.append(el)
    }
    spare.forEach(el => el.remove())
  },

  newRow() {
    const el = document.createElement("div")
    el.className = "grid-row"
    el.setAttribute("role", "row")
    return el
  },

  // Fills a line's element: a group heading, a row, or a placeholder. A row
  // laid out as before keeps its cell elements (so the focused cell stays
  // focused) and only their contents are drawn again.

  fill(el, line) {
    el.dataset.line = line
    el.setAttribute("aria-rowindex", String(line + 2))
    el.style.transform = `translateY(${line * this.rowHeight}px)`
    el.style.width = `${this.columns.width}px`
    el.removeAttribute("aria-expanded")
    if (this.view.group_by) el.setAttribute("aria-level", "2")
    else el.removeAttribute("aria-level")
    const item = this.display.item(line)
    if (item.group) {
      el.dataset.layout = ""
      el.replaceChildren()
      return this.fillGroup(el, item)
    }
    if (item.groupFooter) {
      return this.fillGroupSummary(el, item)
    }

    const row = this.source.row(item.row)
    el.className = row ? "grid-row" : "grid-row grid-row--loading"
    el.dataset.row = row ? row.id : ""
    el.dataset.filled = String(Boolean(row))
    const { list, frozen } = this.columns
    const [ from, to ] = this.window
    const indexes = []
    for (let c = 0; c < frozen; c++) indexes.push(c)
    for (let c = from; c < to; c++) indexes.push(c)
    const layout = `${list.map(column => `${column.field.key}:${column.width}`).join()}|${frozen}|${from}|${to}|${this.rowHeightName}`
    if (el.dataset.layout === layout) {
      const cells = [ ...el.children ].filter(child => child.dataset.c)
      indexes.forEach((c, k) => this.cell(row, c, cells[k]))
      return
    }
    el.dataset.layout = layout
    el.replaceChildren(...indexes.slice(0, frozen).map(c => this.cell(row, c)))
    if (from > frozen) el.append(this.spacer(list[from].left - this.columns.frozenWidth))
    el.append(...indexes.slice(frozen).map(c => this.cell(row, c)))
  },

  spacer(width) {
    const spacer = document.createElement("div")
    spacer.className = "grid-spacer"
    spacer.style.width = `${width}px`
    return spacer
  },

  // Draws one cell, into a new element or into the one it had (reuse).

  cell(row, c, reuse) {
    const column = this.columns.list[c]
    const field = column.field
    const type = cellFor(field)
    const cell = reuse || document.createElement("div")
    cell.replaceChildren()
    cell.className = `grid-cell grid-cell--${type.align}`
    if (this.wrapsField(field)) cell.classList.add("grid-cell--wrap")
    cell.setAttribute("role", "gridcell")
    cell.setAttribute("aria-colindex", String(c + 1))
    cell.dataset.c = c
    if (!reuse) cell.tabIndex = -1
    cell.style.width = `${column.width}px`
    cell.removeAttribute("title")
    if (c < this.columns.frozen) {
      cell.classList.add("grid-cell--frozen")
      cell.style.left = `${column.left}px`
    }
    if (c === this.columns.frozen - 1) cell.classList.add("grid-cell--frozen-last")
    cell.toggleAttribute("aria-readonly", Boolean(field.system || !type.editor))
    if (cell.hasAttribute("aria-readonly")) cell.setAttribute("aria-readonly", "true")
    if (!row) return cell

    const value = document.createElement("span")
    value.className = "grid-cell__value"
    type.draw(value, row.values[field.key], field, this.ctx, row)
    // Find's matches (#101), the current one marked more strongly.
    const found = this.findMatch(row.id, field.key)
    if (found) {
      cell.classList.add("grid-cell--match")
      if (found === "current") cell.classList.add("grid-cell--match-current")
      this.highlightFind(value, this.findQuery)
    }
    if (field.primary) {
      value.classList.add("grid-cell__title")
      cell.append(...this.rowControls(row), value, this.openButton(row))
    } else {
      cell.append(value)
      const address = addressOf(field.type, row.values[field.key])
      if (address) cell.append(this.linkButton(field, row.values[field.key], address))
    }
    const refused = this.refused.get(`${row.id}:${field.key}`)
    if (refused) {
      cell.classList.add("grid-cell--refused")
      cell.title = refused
    }
    return cell
  },

  // Opens what the value is: a page, an email, a call. Beside the value, so
  // a click on the value itself still only chooses the cell.
  linkButton(field, value, address) {
    const link = document.createElement("a")
    link.className = "grid-open grid-link"
    link.href = address
    if (field.type === "url") Object.assign(link, { target: "_blank", rel: "noopener noreferrer" })
    link.tabIndex = -1
    link.contentEditable = "false" // the active cell is editable, and a link in editable text does not open
    link.dataset.link = ""
    link.setAttribute("aria-label", `${VERB[field.type]} ${value}`)
    link.title = `${VERB[field.type]} ${value}`
    link.append(this.icon(field.type === "url" ? "globe" : field.type === "email" ? "mail" : "phone"))
    return link
  },

  // Opened here rather than left to the browser, which differs inside an editable cell.
  followLink(event) {
    const link = event.target.closest?.("[data-link]")
    if (!link || event.metaKey || event.ctrlKey || event.shiftKey) return
    event.preventDefault()
    if (link.target === "_blank") window.open(link.href, "_blank", "noopener,noreferrer")
    else window.location.href = link.href
  },

  openButton(row) {
    const button = document.createElement("button")
    button.type = "button"
    button.className = "grid-open"
    button.tabIndex = -1
    button.dataset.open = row.id
    button.setAttribute("aria-label", `Open ${row.title || "Untitled"}`)
    button.title = "Open the row (Ctrl+Enter)"
    button.append(this.icon("maximize-2"))
    return button
  },

  wrapsField(field) {
    return [ "text", "long_text", "url", "email", "phone" ].includes(field.type) ||
      (field.type === "formula" && field.options?.result_type === "text")
  },

  highlightFind(root, query) {
    const needle = query.toLowerCase()
    if (!needle) return
    const walker = document.createTreeWalker(root, NodeFilter.SHOW_TEXT)
    const nodes = []
    let node
    while ((node = walker.nextNode())) {
      if (node.nodeValue && node.nodeValue.toLowerCase().includes(needle)) nodes.push(node)
    }
    for (const textNode of nodes) {
      const text = textNode.nodeValue
      const lower = text.toLowerCase()
      const frag = document.createDocumentFragment()
      let at = 0
      while (at < text.length) {
        const hit = lower.indexOf(needle, at)
        if (hit < 0) {
          frag.append(text.slice(at))
          break
        }
        if (hit > at) frag.append(text.slice(at, hit))
        const mark = document.createElement("mark")
        mark.className = "grid-find-match"
        mark.textContent = text.slice(hit, hit + needle.length)
        frag.append(mark)
        at = hit + needle.length
      }
      textNode.replaceWith(frag)
    }
  },

  icon(name) {
    const template = this.icons[name]
    const svg = template ? template.content.firstElementChild.cloneNode(true) : document.createElement("span")
    svg.classList.add("icon")
    return svg
  }
}
