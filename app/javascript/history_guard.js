// Lets the page take a back gesture for itself before Turbo restores the
// page before (M14: the phone's sidebar closes on it). application.js imports
// this before Turbo, so this listener on window is the first and can stop
// the event; a taker answers true when it took it.
const takers = new Set()

window.addEventListener("popstate", event => {
  for (const take of takers) {
    if (take(event)) return event.stopImmediatePropagation()
  }
})

export function takeBackGesture(taker) {
  takers.add(taker)
  return () => takers.delete(taker)
}
