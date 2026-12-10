// The workspace's clock (the zone an owner sets, in the page's head): every
// time is shown and entered on it, whatever zone the browser is in. Times
// travel as ISO 8601 in UTC; on the clock they are "2026-11-29T14:02:05".
let parts = null, read = null

export function zone() {
  const name = document.querySelector('meta[name="datum-time-zone"]')?.content || "UTC"
  if (read !== name) {
    read = name
    parts = new Intl.DateTimeFormat("en-US", {
      timeZone: known(name) ? name : "UTC", hourCycle: "h23", era: "short",
      year: "numeric", month: "2-digit", day: "2-digit", hour: "2-digit", minute: "2-digit", second: "2-digit"
    })
  }
  return parts.resolvedOptions().timeZone
}

function known(name) {
  try { return Boolean(new Intl.DateTimeFormat("en-US", { timeZone: name })) } catch { return false }
}

// A moment (a Date or ISO text) on the clock, or null.
export function wall(moment) {
  const date = new Date(moment)
  if (moment === null || Number.isNaN(date.getTime())) return null
  zone()
  const found = Object.fromEntries(parts.formatToParts(date).map(part => [ part.type, part.value ]))
  return `${found.year.padStart(4, "0")}-${found.month}-${found.day}T${found.hour}:${found.minute}:${found.second}`
}

// The moment a time on the clock is, as ISO 8601 in UTC, as the server
// stores it. The offset is found twice: near a change of the clocks the
// first guess may be on its other side.
export function instant(text) {
  const asUTC = value => Date.parse(`${value}Z`)
  const wanted = asUTC(text)
  if (Number.isNaN(wanted)) return null
  let at = wanted
  for (let i = 0; i < 2; i++) at = wanted - (asUTC(wall(at)) - at)
  return new Date(at).toISOString().replace(/\.\d{3}Z$/, "Z")
}
