import { isStrayPress } from "double_press"
import { isSentAgain } from "sends"

// Keeps the second press of a double click, a double tap or an Enter pressed
// twice from acting on anything but what the first one acted on. Which press
// that is, double_press.js says as it goes down (the same rule as in Rapport
// and Cairn: change it there too), and sends.js for a button that sends by
// script. Here the whole of such a press is ignored,
// from its start to its end: the page never hears half of one.
//
// Just after a question is answered confirm.js decides instead, and says so
// with data-answered. A page loaded in full by the first press is kept by
// layouts/shared/_press_script until this has run.
const root = document.documentElement
const PRESSES = [ "pointerdown", "mousedown", "touchstart", "pointerup", "mouseup", "touchend", "click", "dblclick", "auxclick", "keydown", "keypress", "keyup" ]
const ignored = new Set() // by key, or by the pointer's id
let cells = null // the grid whose cells took the last key
let pointer = null // the last one pressed: a mouse's or a touch's own events do not say theirs

function guard(event) {
  if (!event.isTrusted || root.classList.contains("put-away")) return
  const { type } = event
  const key = event instanceof KeyboardEvent ? event.key : null
  if (type === "pointerdown") {
    pointer = event.pointerId
    ignored.delete(pointer)
  } else if (type === "keydown" && !event.repeat) {
    ignored.delete(key)
  } else if (type.endsWith("click") && event.detail === 0) {
    return // made with a key, or by a screen reader
  }
  const id = key ?? pointer
  if (type === "pointerdown" || type === "keydown") {
    const [ stray, again ] = [ isStrayPress(event), isSentAgain(event) ] // both hear of every press
    const grid = key && gridOf(event.target)
    if ((again || (stray && !(grid && grid === cells && isTyping(event.target)))) && !root.hasAttribute("data-answered")) ignored.add(id)
    else cells = grid
  }
  if (!ignored.has(id)) return
  if (event.cancelable && type !== "touchstart") event.preventDefault() // a touch may still scroll
  event.stopImmediatePropagation()
}

// In a grid's cells Enter is typing: it opens a cell and goes on to the next as
// fast as it is pressed. Not in an editor where Enter picks or opens something:
// a list's, or a file's link and buttons.
function gridOf(target) {
  return target instanceof Element && !target.closest("button") ? target.closest(".grid-main") : null
}

function isTyping(target) {
  return !target.closest(".grid-editor") || target.matches("textarea, input:not([role=combobox], [type=file])")
}

PRESSES.forEach(type => window.addEventListener(type, guard, { capture: true, passive: false }))
