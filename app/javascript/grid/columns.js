// The view's visible fields, left to right, with their widths and places.
// The primary field is always first; frozen fields stay put when the grid
// scrolls sideways. With more than WINDOW_FROM fields, only those on screen
// (and a few either side) are drawn.
export const PRIMARY_WIDTH = 240
export const DEFAULT_WIDTH = 180
export const MIN_WIDTH = 60
export const MAX_WIDTH = 800
const WINDOW_FROM = 40
const SPARE = 2

export function columnsFor(fields, view) {
  const hidden = new Set(view.hidden_fields || [])
  const order = view.field_order || []
  const byKey = new Map(fields.map(field => [ field.key, field ]))
  const primary = fields.find(field => field.primary)
  const ordered = [ ...order.map(key => byKey.get(key)), ...fields.filter(field => !order.includes(field.key)) ]
  const visible = [ primary, ...ordered.filter(field => field && !field.primary && !hidden.has(field.key)) ].filter(Boolean)

  let left = 0
  const list = visible.map((field, index) => {
    const width = (view.field_widths || {})[field.key] || (field.primary ? PRIMARY_WIDTH : DEFAULT_WIDTH)
    const column = { field, index, width, left }
    left += width
    return column
  })
  const frozen = Math.min(Math.max(1, view.frozen_fields || 1), list.length)
  return { list, width: left, frozen, frozenWidth: list.slice(0, frozen).reduce((sum, c) => sum + c.width, 0) }
}

// [first, last) of the unfrozen columns to draw for a scroll position.
export function columnWindow(columns, scrollLeft, viewWidth) {
  const { list, frozen } = columns
  if (list.length <= WINDOW_FROM) return [ frozen, list.length ]

  const from = scrollLeft + columns.frozenWidth
  const to = scrollLeft + viewWidth
  let first = frozen
  while (first < list.length - 1 && list[first].left + list[first].width <= from) first++
  let last = first
  while (last < list.length && list[last].left < to) last++
  return [ Math.max(frozen, first - SPARE), Math.min(list.length, last + SPARE) ]
}
