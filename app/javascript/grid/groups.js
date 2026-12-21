import { groupKey } from "grid/display"
import { cellFor } from "grid/cells"

// Group headings, mixed into Grid: a heading is a line of its own, and
// Enter, Space or a click folds its group. Its contents stay at the left
// edge of the grid however far it is scrolled sideways (grid.css).
export default {
  fillGroup(el, item) {
    const { group } = item
    const open = !this.collapsed.has(groupKey(group))
    el.className = "grid-row grid-row--group"
    el.dataset.row = ""
    el.dataset.filled = "true"
    el.setAttribute("aria-expanded", String(open))
    el.setAttribute("aria-level", "1")
    const cell = document.createElement("div")
    cell.className = "grid-cell grid-cell--group"
    cell.setAttribute("role", "gridcell")
    cell.setAttribute("aria-colindex", "1")
    cell.setAttribute("aria-colspan", String(this.columns.list.length))
    cell.dataset.c = 0
    cell.dataset.group = item.g
    cell.tabIndex = -1
    const chevron = this.icon("chevron-down")
    chevron.classList.add("grid-group__chevron")
    const name = document.createElement("span")
    name.className = "grid-group__name"
    if (group.more) {
      name.textContent = "More groups"
    } else {
      const field = this.fields.find(f => f.key === this.view.group_by?.field)
      const type = field && cellFor(field)
      if (type?.groupName) name.textContent = type.groupName(group.value)
      else if (field && group.value !== null && !(Array.isArray(group.value) && !group.value.length)) type.draw(name, group.value, field, this.ctx, null)
      else name.textContent = "Empty"
    }
    const count = document.createElement("span")
    count.className = "muted label"
    count.textContent = group.count === 1 ? "1 row" : `${group.count.toLocaleString()} rows`
    const head = document.createElement("span")
    head.className = "grid-group__head"
    head.append(chevron, name, count)
    cell.append(head)
    el.append(cell)
  },

  toggleGroup(group) {
    const key = groupKey(group)
    this.collapsed.has(key) ? this.collapsed.delete(key) : this.collapsed.add(key)
    const line = this.active.r
    this.updateDisplay()
    this.active.r = Math.min(line, this.display.count - 1)
    this.repaint()
  }
}
