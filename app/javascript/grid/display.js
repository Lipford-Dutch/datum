// What each line of the grid shows: a row, or, when the view is grouped, a
// group's heading followed by its rows (and an optional group summary footer)
// unless the group is collapsed.
// Lines are counted from 0; row indexes are the rows' places in the view.
export class Display {
  constructor(total, groups, collapsed, { groupFooters = false } = {}) {
    this.total = total
    this.groups = groups
    this.groupFooters = groupFooters
    if (!groups) return

    this.heads = []
    this.hasFooter = []
    let line = 0
    groups.forEach((group, g) => {
      this.heads.push(line)
      const open = !collapsed.has(groupKey(group))
      const footer = open && groupFooters && !group.more && Boolean(group.summaries)
      this.hasFooter.push(footer)
      line += 1 + (open ? group.count + (footer ? 1 : 0) : 0)
    })
    this.lines = line
    this.collapsed = collapsed
  }

  get count() {
    return this.groups ? this.lines : this.total
  }

  // { row }, { group }, or { groupFooter } (with the group's index g) for a line.
  item(line) {
    if (!this.groups) return { row: line }

    let low = 0, high = this.heads.length - 1
    while (low < high) {
      const mid = (low + high + 1) >> 1
      if (this.heads[mid] <= line) low = mid
      else high = mid - 1
    }
    const group = this.groups[low]
    const offset = line - this.heads[low]
    if (offset === 0) return { group, g: low }
    if (this.hasFooter[low] && offset === group.count + 1) return { groupFooter: group, g: low }
    return { row: group.start + offset - 1, g: low }
  }

  // The line a row index is on, or null when its group is collapsed.
  lineOf(row) {
    if (!this.groups) return row

    const g = this.groups.findIndex(group => row >= group.start && row < group.start + group.count)
    if (g < 0 || this.collapsed.has(groupKey(this.groups[g]))) return null
    return this.heads[g] + 1 + row - this.groups[g].start
  }
}

// A stable name for a group, to remember it collapsed across reloads.
export function groupKey(group) {
  return group.more ? "more" : JSON.stringify(group.value)
}
