import { Turbo } from "@hotwired/turbo-rails"
import { confirm } from "confirm"
import { takeBackGesture } from "history_guard"

// Nothing typed is lost on the way out. What saves on its own (a page's
// title and body, a row's fields) guards itself here while it is on the page.
// Leaving, by a link, by Back or Forward, or by closing a side panel, first
// waits for what is still to save, and asks once when something would not.
// Closing or reloading the tab asks in the browser's own words.
//
// A guard has: element; unsaved, whether anything is not saved yet; save();
// settle(), which saves what is left and answers whether all of it is;
// problems, why it is not; and abandon(), to leave it behind.
const guards = new Set()

export function guardLeaving(guard) {
  guards.add(guard)
  return () => guards.delete(guard)
}

const unsavedIn = place => [ ...guards ].filter(guard => guard.unsaved && place.contains(guard.element))

// Whether what is in place may go: all of it is saved, or the member chose
// to leave what could not be.
export async function mayLeave(place, question, action) {
  const refused = []
  for (const guard of unsavedIn(place)) {
    if (!(await guard.settle())) refused.push(guard)
  }
  if (!refused.length) return true
  if (!await confirm(`${question} ${refused.map(guard => guard.problems).join(" ")}`, { action })) return false
  refused.forEach(guard => guard.abandon())
  return true
}

const mayLeavePage = () => mayLeave(document, "Leave without saving?", "Leave")

// The last place asked for, while what is unsaved is being saved.
let going = null

document.addEventListener("turbo:before-visit", async event => {
  if (!unsavedIn(document).length) return
  event.preventDefault()
  const waiting = going !== null
  going = event.detail.url
  if (waiting) return
  const leave = await mayLeavePage()
  const url = going
  going = null
  if (leave) Turbo.visit(url)
})

// Turbo does not ask before a visit by Back or Forward, and the address has
// changed already: step back to where the member was, and go on from there.
let returned = null

takeBackGesture(event => {
  if (returned) {
    returned()
    return true
  }
  const steps = event.state?.turbo?.restorationIndex - Turbo.navigator.history.currentIndex
  if (!steps || !unsavedIn(document).length) return false
  comeBack(steps)
  return true
})

async function comeBack(steps) {
  await new Promise(resolve => {
    returned = resolve
    window.history.go(-steps)
  })
  returned = null
  if (await mayLeavePage()) window.history.go(steps)
}

window.addEventListener("beforeunload", event => {
  const unsaved = unsavedIn(document)
  if (!unsaved.length) return
  unsaved.forEach(guard => guard.save())
  event.preventDefault()
})
