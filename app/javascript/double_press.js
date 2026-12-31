// The second press of a double click or a double tap acts only on what the
// first one acted on. If something else lies there by then, or the same button
// now does something else, it does nothing, and nothing is shown.
//
// This is asked as a press goes down; confirm.js carries the answer to the rest
// of that press.
//
// Enter and Space press what has the focus, so the same goes for them, wherever
// that is on the page. A key held down goes on pressing, so it is asked again
// each time.
//
// Turning pages is the exception: Next pressed twice quickly means two pages on.
// So is a control with data-quick-press or an editor toolbar's button
// (type=button), which takes every press even if its label or the form's hidden
// fields change, as long as it is still the same element. Only for a control
// that changes the screen and sends nothing.
//
// TIME is the usual double click time of Windows and macOS, counted from when
// the last press was let go. NEAR is in CSS pixels: a hand on a mouse hardly
// moves between two clicks, a finger does. Both are less than the way from one
// button to the middle of the next: 44 pixels on a touch screen.
const TIME = 500
const NEAR = { mouse: 10, touch: 30, pen: 30 }
const CONTROL = "a[href], button, summary, input, select, textarea, label, [role=button], [role=option], " +
  "[data-row-link-url], [data-action*='click']:not(body)"

const MODIFIERS = ["Shift", "Control", "Alt", "Meta"]
const BUTTONS = ["button", "submit", "reset", "image", "checkbox", "radio"]

let first = null // Of a pointer: { time, spots, things, dragged }
let down = null // Where the pointer that is down went down, and on what: { id, x, y, control }
let firstKey = null // { time, key, thing }
let sent = null // The form that press has sent: { form, submitter }

// Whoever has typed something since is not double clicking.
window.addEventListener("beforeinput", () => { first = null }, true)

window.addEventListener("pointerup", ({ pointerId, timeStamp, clientX, clientY, pointerType }) => {
  if (!first || pointerId !== down?.id) return
  first.time = timeStamp
  // Whoever drags is not double clicking, unless it turns out to be a click.
  first.dragged = Math.hypot(clientX - down.x, clientY - down.y) > nearFor(pointerType)
  if (first.dragged) first.spots.push({ x: clientX, y: clientY })
}, true)
// A hand that slides on a button presses it all the same.
window.addEventListener("click", ({ target }) => {
  if (first?.dragged && down?.control && thingAt(target).control === down.control) first.dragged = false
}, true)
// The browser took the press for scrolling or for a drag of its own.
window.addEventListener("pointercancel", ({ pointerId }) => { if (pointerId === down?.id) first = null }, true)
window.addEventListener("keyup", ({ key, timeStamp }) => { if (firstKey?.key === key) firstKey.time = timeStamp }, true)

// On a slow page a button still lies there after its form was sent and answered.
// Pressing it again would do the same thing twice. What could not be sent, or was
// refused, can be sent again at once.
document.addEventListener("turbo:submit-start", ({ detail: { formSubmission } }) => {
  sent = { form: formSubmission.formElement, submitter: formSubmission.submitter }
})
document.addEventListener("turbo:submit-end", ({ detail: { success, formSubmission } }) => {
  if (!success && formSubmission.formElement === sent?.form) sent = null
})

// A page loaded in full starts without this memory: shared/_press_script reads it.
// The time is one by the computer's clock, reckoned now: the page's own clock,
// and so performance.timeOrigin, falls behind while the computer sleeps.
window.addEventListener("pagehide", () => {
  const time = Math.max(first?.things[0].control && !first.dragged ? first.time : 0, firstKey?.thing.control ? firstKey.time : 0)
  if (!time) return
  try { window.sessionStorage.setItem("datum:pressed", Math.round(Date.now() - performance.now() + time)) } catch {}
})

export function isStrayPress(event) {
  return event.type === "keydown" ? isStrayKey(event) : isStrayPointer(event)
}

function isStrayKey({ key, repeat, timeStamp: time, target }) {
  if (key !== "Enter" && key !== " ") {
    if (!MODIFIERS.includes(key)) firstKey = null // Whoever pressed Tab chose what has the focus.
    return false
  }
  const thing = thingAt(target)
  // Enter picks what a record picker's open list highlights; once the list is closed it sends the form.
  if (thing.control?.matches("[role=combobox]")) thing.does += thing.control.getAttribute("aria-expanded")
  if (key === " " && thing.control?.matches("input, textarea") && !BUTTONS.includes(thing.control.type)) return false // Typed.

  // One held down since before this page was loaded has no first.
  const again = firstKey ? repeat || time - firstKey.time < TIME : repeat
  // Enter in a text field sends its form too.
  const hasSent = sent && thing.control && (sent.submitter === thing.control || sent.form === thing.control.form)
  if (again && (hasSent || !(firstKey && same(thing)(firstKey.thing)))) {
    if (firstKey) Object.assign(firstKey, { time, key })
    return true
  }
  firstKey = { time, key, thing }
  sent = null
  return false
}

function isStrayPointer(event) {
  firstKey = down = null
  if (first?.dragged) first = null
  if (event.button !== 0 || !event.isPrimary) return false

  const { timeStamp: time, clientX: x, clientY: y } = event
  const near = nearFor(event.pointerType)
  const thing = thingAt(event.target)
  down = { id: event.pointerId, x, y, control: thing.control }
  const hasSent = sent && thing.control && sent.submitter === thing.control
  const there = first?.spots.some((spot) => Math.hypot(x - spot.x, y - spot.y) <= near)
  if (there && time - first.time < TIME && (hasSent || !first.things.some(same(thing)))) {
    first.time = time // A third press is no more meant than the second.
    return true
  }
  // A press beside a button did nothing, so the next may well be on the button,
  // if that was there already.
  sent = null
  first = { time, spots: [ { x, y } ], things: thing.control ? [ thing ] : [ thing, ...around(x, y, near) ] }
  return false
}

function nearFor(pointerType) {
  return NEAR[pointerType] ?? NEAR.mouse
}

// A page redrawn has new elements: a button in it that looks the same is another.
function same(thing) {
  return (other) => (other.control === thing.control && (other.does === thing.does || thing.control?.matches("[data-quick-press], lexxy-toolbar button[type=button]"))) || (thing.turns && other.turns === thing.turns)
}

function thingAt(element) {
  const found = element instanceof Element ? element.closest(CONTROL) : null
  const control = found instanceof HTMLLabelElement ? found.control || found : found
  return { control, does: control && whatItDoes(control), turns: control?.matches("a[rel=next], a[rel=prev]") && control.rel }
}

function whatItDoes(control) {
  const { form } = control
  const hidden = [ ...form?.elements ?? [] ].filter(({ type, name }) => type === "hidden" && name !== "authenticity_token")
  return JSON.stringify([ control.getAttribute("href"), control.dataset.rowLinkUrl, control.getAttribute("formaction"),
    control.getAttribute("aria-label"), BUTTONS.includes(control.type) && control.value,
    form?.getAttribute("action"), hidden.map(({ name, value }) => [ name, value ]) ])
}

function around(x, y, near) {
  const things = []
  for (const distance of [ near / 2, near ]) {
    for (let angle = 0; angle < 2 * Math.PI; angle += Math.PI / 4) {
      things.push(thingAt(document.elementFromPoint(x + distance * Math.cos(angle), y + distance * Math.sin(angle))))
    }
  }
  return things
}
