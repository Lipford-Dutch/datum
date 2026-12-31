// A button that sends by script, not through a form, says so with data-sends.
// Pressed again it does nothing while what it sent is unanswered, nor within
// half a second of the last press's release: what double_press.js sees to for a
// form's button. What was refused can be sent again at once, and what is not
// answered in PATIENCE can be too: the page has given up on it by then. An
// answer that comes after all still counts for its own press, no other.
//
// What such a button sends goes through sentBy, which keeps data-sends at
// "waiting" until the answer. presses.js asks isSentAgain as a press goes down.
const TIME = 500
export const PATIENCE = 5000 // ms; also how long the grid holds what is typed for a new row (grid/held_keys.js)

let press = null // The last one: { time, key }, the time of its release once let go
let sent = null // What sent last: { button, press }
const waits = new WeakMap() // button => what it sent last

window.addEventListener("pointerdown", ({ timeStamp }) => { press = { time: timeStamp } }, true)
window.addEventListener("keydown", ({ timeStamp, key, repeat }) => { if (!repeat) press = { time: timeStamp, key } }, true)
window.addEventListener("pointerup", ({ timeStamp }) => { if (press) press.time = timeStamp }, true)
window.addEventListener("keyup", ({ timeStamp, key }) => { if (press?.key === key) press.time = timeStamp }, true)

export function isSentAgain(event) {
  const button = senderOf(event)
  if (!button) return false
  if (button.dataset.sends === "waiting" || event.repeat) return true // A key held down is one press.
  if (sent?.button !== button || event.timeStamp - sent.press.time >= TIME) return false
  sent.press = press // A third press is no more meant than the second.
  return true
}

// answer: the promise of send's answer (grid/api.js), made in the click itself.
export async function sentBy(button, answer) {
  if (!button) return answer
  const mine = sent = { button, press: press ?? { time: 0 } }
  const free = () => { if (waits.get(button) === mine) button.dataset.sends = "" }
  waits.set(button, mine)
  button.dataset.sends = "waiting"
  const timer = setTimeout(free, PATIENCE)
  const { ok } = await answer
  clearTimeout(timer)
  free()
  if (!ok && sent === mine) sent = null
  return answer
}

// The button a press may make send: Enter in a text field sends its form too.
function senderOf({ type, key, button, target }) {
  if (!(target instanceof Element) || (type === "keydown" ? key !== "Enter" && key !== " " : button !== 0)) return null
  if (key === "Enter" && target.matches("input")) return target.form?.querySelector("[data-sends]")
  return target.closest("[data-sends]")
}
