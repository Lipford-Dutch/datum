// Dates in the member's own way of writing them (in UTC, which is how datum
// keeps times). Copying gives 2026-11-29 or 2026-11-29 14:02:05, which paste back.
const dateFormat = new Intl.DateTimeFormat(undefined, { dateStyle: "medium", timeZone: "UTC" })
const timeFormat = new Intl.DateTimeFormat(undefined, { dateStyle: "medium", timeStyle: "short", timeZone: "UTC" })

function shown(value) {
  if (!value) return ""
  if (/^\d{4}-\d{2}-\d{2}$/.test(value)) {
    const [ y, m, d ] = value.split("-").map(Number)
    const day = new Date(0)
    day.setUTCFullYear(y, m - 1, d)
    return dateFormat.format(day)
  }
  const moment = new Date(value)
  return Number.isNaN(moment.getTime()) ? value : `${timeFormat.format(moment)} UTC`
}

const written = value => (value ? value.replace("T", " ").replace(/Z$/, "") : "")

export const date = {
  align: "start",
  editor: "date",
  draw(el, value) {
    el.textContent = shown(value)
  },
  text: written,
  input: value => (value ? value.replace(/Z$/, "") : "")
}

export const time = { ...date, editor: null }
