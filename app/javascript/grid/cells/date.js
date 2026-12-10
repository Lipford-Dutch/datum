import { wall, zone } from "clock"

// Dates in the member's own way of writing them; a time is on the
// workspace's clock. Copying gives 2026-11-29 or 2026-11-29 14:02:05, which
// paste back.
const dateFormat = new Intl.DateTimeFormat(undefined, { dateStyle: "medium", timeZone: "UTC" })
let timeFormat = null

const DAY = /^\d{4}-\d{2}-\d{2}$/

function shown(value) {
  if (!value) return ""
  if (DAY.test(value)) {
    const [ y, m, d ] = value.split("-").map(Number)
    const day = new Date(0)
    day.setUTCFullYear(y, m - 1, d)
    return dateFormat.format(day)
  }
  const moment = new Date(value)
  if (Number.isNaN(moment.getTime())) return value
  if (timeFormat?.zone !== zone()) timeFormat = { zone: zone(), format: new Intl.DateTimeFormat(undefined, { dateStyle: "medium", timeStyle: "short", timeZone: zone() }) }
  return timeFormat.format.format(moment)
}

// A value on the clock, to edit: 2026-11-29, or 2026-11-29T14:02:05.
export const onTheClock = value => (!value || DAY.test(value) ? value || "" : wall(value) ?? "")

export const date = {
  align: "start",
  editor: "date",
  draw(el, value) {
    el.textContent = shown(value)
  },
  text: value => onTheClock(value).replace("T", " "),
  input: onTheClock
}

export const time = { ...date, editor: null }
