import { instant, wall, zone } from "clock"

// Days for the calendar, on the workspace's clock (clock.js). A day is a
// key, "2026-11-29". A date-only value is its own day and never shifts; a
// value with a time (stored in UTC) falls on the day it is at the workspace,
// and keeps its time of day when it moves. The Dates made here are only for
// counting days.
const pad = number => String(number).padStart(2, "0")

export const DATE_ONLY = /^\d{4}-\d{2}-\d{2}$/

export function dayKey(date) {
  return `${String(date.getFullYear()).padStart(4, "0")}-${pad(date.getMonth() + 1)}-${pad(date.getDate())}`
}

// Local midnight of a day.
export function fromKey(key, hours = 0, minutes = 0, seconds = 0) {
  const [ year, month, day ] = key.split("-").map(Number)
  const date = new Date(year, month - 1, day, hours, minutes, seconds)
  date.setFullYear(year)
  return date
}

export function addDays(key, count) {
  const date = fromKey(key)
  date.setDate(date.getDate() + count)
  return dayKey(date)
}

export function daysBetween(from, to) {
  return Math.round((fromKey(to) - fromKey(from)) / 86_400_000)
}

export function weekStartOf(key, weekStart) {
  return addDays(key, -((fromKey(key).getDay() - weekStart + 7) % 7))
}

export const today = () => wall(new Date()).slice(0, 10)

// The first moment of a day, for the range a calendar asks for: with no
// offset, so the server reads it on the workspace's clock.
export const startOf = key => `${key}T00:00:00`

// The day a stored value falls on, or null.
export function dayOf(value) {
  if (!value) return null
  if (DATE_ONLY.test(value)) return value
  return wall(value)?.slice(0, 10) ?? null
}

const includesTime = field => field.options?.include_time === true || field.options?.result_type === "datetime" // a formula that works out a time

// The value to write to put a field on day: a date-only field takes the
// day; one with a time keeps the time of day it had (9:00 when it had none).
export function valueOn(field, value, day) {
  if (!includesTime(field)) return day
  const old = value && !DATE_ONLY.test(value) ? wall(value) : null
  return instant(`${day}T${old ? old.slice(11) : "09:00:00"}`)
}

// The time of day to show before a title, for a field with a time.
const timeFormat = new Intl.DateTimeFormat(undefined, { hour: "numeric", minute: "2-digit", timeZone: zone() })
export function timeOf(field, value) {
  return includesTime(field) && value && !DATE_ONLY.test(value) ? timeFormat.format(new Date(value)) : ""
}

const dayFormat = new Intl.DateTimeFormat(undefined, { weekday: "long", day: "numeric", month: "long", year: "numeric" })
const shortFormat = new Intl.DateTimeFormat(undefined, { day: "numeric", month: "short", year: "numeric" })
const monthFormat = new Intl.DateTimeFormat(undefined, { month: "long", year: "numeric" })
const weekdayFormat = new Intl.DateTimeFormat(undefined, { weekday: "short" })

export const dayName = key => dayFormat.format(fromKey(key))
export const shortName = key => shortFormat.format(fromKey(key))
export const monthName = key => monthFormat.format(fromKey(key))
export const weekdayName = key => weekdayFormat.format(fromKey(key))
