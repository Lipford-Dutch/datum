import { Turbo } from "@hotwired/turbo-rails"
import { confirm } from "confirm"
import { takeBackGesture } from "history_guard"

// Nothing typed is lost on the way out. What saves on its own (a page's
// title and body, a row's fields) guards itself here while it is on the page.
// Leaving, by a link, by Back or Forward, by a button that sends the page
// elsewhere, or by closing a side panel, first waits a moment for what is
// still to save, and asks once when something would not or takes too long.
// Closing or reloading the tab asks in the browser's own words.
//
// A guard has: element; unsaved, whether anything is not saved yet; waiting,
// whether a save is on its way; save(); settle(), which saves what is left
// and answers whether all of it is; problems, why it is not; and abandon(),
// to leave it behind.
const PATIENCE = 3000 // ms to wait for a save before asking
const guards = new Set()

export function guardLeaving(guard) {
  guards.add(guard)
  return () => guards.delete(guard)
}

const unsavedIn = place => [ ...guards ].filter(guard => guard.unsaved && place.contains(guard.element))

const why = guard => guard.waiting ? "Still saving: datum has not answered yet." : guard.problems || "Not saved yet."
const reasons = place => [ ...new Set(unsavedIn(place).map(why)) ].join(" ")

// What a promise answers, or undefined when it has not in a few seconds.
export function soon(promise) {
  return Promise.race([ promise, new Promise(resolve => setTimeout(resolve, PATIENCE)) ])
}

// Whether what is in place may go: all of it is saved, or the member chose
// to leave what is not. The question keeps to what is so while it is open: the
// reason changes when a save is refused, and once everything is saved (an
// upload ended, a slow save came through) it answers itself.
export async function mayLeave(place, question, action, answered = null) {
  if (!unsavedIn(place).length) return true
  const settled = Promise.all(unsavedIn(place).map(guard => guard.settle())).then(() => !unsavedIn(place).length)
  if (await soon(settled)) return true
  let watch
  const leave = await confirm(`${question} ${reasons(place)}`, {
    action,
    answered,
    opened: dialog => {
      watch = setInterval(() => unsavedIn(place).length ? dialog.say(reasons(place)) : dialog.answer("yes"), 200)
    }
  })
  clearInterval(watch)
  if (leave) unsavedIn(place).forEach(guard => guard.abandon())
  return leave
}

// Going on from the page: one question at a time, and the last way out chosen
// is the one taken. Once the member chose to stay, that question is over, and
// another way out is asked about anew.
let onward = null

async function leaveFor(go) {
  if (onward && !onward.stayed) {
    onward.go = go
    return
  }
  const mine = onward = { go, stayed: false }
  const leave = await mayLeave(document, "Leave without saving?", "Leave", yes => { mine.stayed = !yes })
  if (onward === mine) onward = null
  if (leave) mine.go()
}

document.addEventListener("turbo:before-visit", event => {
  if (!unsavedIn(document).length) return
  event.preventDefault()
  leaveFor(() => Turbo.visit(event.detail.url))
})

// A form that sends the page elsewhere (Move to trash, Add a page) waits
// before it is sent: afterwards the page would be gone or made already. One
// that answers in place, in a frame or marked data-stays, does not leave.
document.addEventListener("turbo:before-fetch-request", event => {
  const form = event.target
  if (!(form instanceof HTMLFormElement) || staysAfter(form) || !unsavedIn(document).length) return
  event.preventDefault()
  leaveFor(event.detail.resume)
})

function staysAfter(form) {
  const frame = form.closest("turbo-frame")
  const target = form.dataset.turboFrame || (frame && (frame.getAttribute("target") || frame.id))
  return "stays" in form.dataset || Boolean(target && target !== "_top")
}

// Turbo does not ask before a visit by Back or Forward, and the address has
// changed already: step back to where the member was, and go on from there.
let returning = false
let passing = false
let wanted = 0

takeBackGesture(event => {
  const steps = event.state?.turbo?.restorationIndex - Turbo.navigator.history.currentIndex
  if (!steps) {
    if (!returning) return false
    returning = false
    const go = wanted
    leaveFor(() => {
      passing = true
      window.history.go(go)
    })
    return true
  }
  if (passing) {
    passing = false
    return false
  }
  if (!returning && !onward && !unsavedIn(document).length) return false
  if (!returning) wanted = steps
  returning = true
  window.history.go(-steps)
  return true
})

window.addEventListener("beforeunload", event => {
  const unsaved = unsavedIn(document)
  if (!unsaved.length) return
  unsaved.forEach(guard => guard.save())
  event.preventDefault()
})
