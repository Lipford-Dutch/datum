// Once a member is signed out, nothing of their pages stays in sight or comes back.
//
// Each signed-in page carries its member's id, and each response says whom it is
// for (authentication.rb): that member's id, another one, or "nobody".

// Tabs of a browser share who is signed in: the member's id, or "nobody" after
// Sign out. A tab that cannot write it leaves a session cookie that names nobody
// (signing in needs cookies anyway): from then on, until the browser session ends,
// no tab trusts the shared value and hides on return until the server answers.
const SHARED = "datum:signed-in"
const UNSHARED = "datum_unshared=1"
const NEUTRAL = "datum" // the title of a hidden page, as in _signed_in_script
const LIMIT = 5000 // ms the server has to confirm whether a page may be shown again
const root = document.documentElement
let asking = false
let leaving = false
let visibleAt = -Infinity

const meta = (name) => document.head.querySelector(`meta[name="${name}"]`)
const member = () => meta("signed-in-as")?.content

function leave(url) {
  if (leaving) return
  leaving = true
  window.putAway()
  if (url) window.location.replace(url)
  else window.location.reload()
}

function tell(whom) {
  try { window.localStorage.setItem(SHARED, whom) } catch {
    document.cookie = `${UNSHARED}; path=/; samesite=lax${window.location.protocol === "https:" ? "; secure" : ""}`
    try { window.localStorage.removeItem(SHARED) } catch {} // Other tabs hear of that.
  }
}

// Null when nobody can say.
function heard() {
  if (document.cookie.split("; ").includes(UNSHARED)) return null
  try { return window.localStorage.getItem(SHARED) } catch { return null }
}

// An answer without the header, such as a proxy's error page, says nothing.
export function isForThisPage(response) {
  const whom = response.headers.get("X-Signed-In-As")
  if (!member() || !whom || whom === member()) return true
  if (whom === "nobody") saySignedOut()
  else leave()
  return false
}

// A response for a Turbo frame must belong to this page's member. If signed out,
// prevent Turbo from rendering "Content missing" so typed text stays in place.
const forPart = new WeakSet()
document.addEventListener("turbo:before-fetch-request", ({ target, detail }) => {
  if (detail.fetchOptions.headers["Turbo-Frame"]) forPart.add(target)
  else forPart.delete(target)
})
document.addEventListener("turbo:before-fetch-response", (event) => {
  const { response } = event.detail.fetchResponse
  const whom = response.headers.get("X-Signed-In-As")
  if (whom && whom !== "nobody") tell(whom)
  if (forPart.has(event.target) && !isForThisPage(response)) event.preventDefault()
})

// A page drawn while hidden stays hidden and re-checks the server.
document.addEventListener("turbo:render", () => {
  if (leaving || !root.classList.contains("put-away")) return
  root.dataset.title = document.title
  document.title = NEUTRAL
  showAgain()
})

// Only the act of signing out writes "nobody" (never an ordinary visit to the
// sign-in page, which may be opened from .signed-out-note to preserve typed text).
document.addEventListener("submit", ({ target }) => {
  if (target.matches("[data-signs-out]")) tell("nobody")
})
document.addEventListener("turbo:submit-end", ({ target, detail: { success } }) => {
  if (success && target.matches("[data-signs-out]")) tell("nobody")
})
window.addEventListener("storage", ({ key, newValue }) => {
  if (leaving || ![ SHARED, null ].includes(key) || !member() || newValue === member()) return
  window.putAway()
  if (newValue === "nobody") return leave(meta("signed-in-as").dataset.signIn)
  cameBack()
})

// Hide before bfcache storage and re-verify on persisted restore.
window.addEventListener("pagehide", ({ persisted }) => {
  if (persisted) window.putAway()
})
window.addEventListener("pageshow", async ({ persisted }) => {
  if (!persisted) return
  leaving = false
  if (root.classList.contains("put-away") && await showAgain()) renewToken()
})

if (root.classList.contains("put-away")) showAgain()
else if (member()) tell(member())
else if (meta("just-signed-out")) tell("nobody")

// One question at a time: a page shown again also restores its title and focus.
async function showAgain() {
  if (leaving || asking) return false

  asking = true
  const yes = await stillSignedIn()
  asking = false
  if (leaving || !yes) return false

  tell(member())
  document.querySelector(".put-away-note")?.remove()
  document.title = root.dataset.title
  delete root.dataset.title
  root.classList.remove("put-away")
  if (window.focusLeft?.isConnected) window.focusLeft.focus({ preventScroll: true })
  return true
}

// If not still signed in, leave for sign-in, or show the notice if unreachable.
async function stillSignedIn() {
  const answer = await askServer()
  if (leaving) return false
  if (answer === "yes") return true

  window.putAway()
  if (answer === null) sayUnknown()
  else leave()
  return false
}

// "yes", "no", or null when the server cannot be reached.
async function askServer() {
  const { content, dataset } = meta("signed-in-as")
  const limit = new AbortController()
  const timer = window.setTimeout(() => limit.abort(), LIMIT)
  try {
    const response = await fetch(`${dataset.check}?member=${encodeURIComponent(content)}`, { cache: "no-store", signal: limit.signal })
    return response.ok ? await response.text() : null
  } catch {
    return null
  } finally {
    window.clearTimeout(timer)
  }
}

// After signing in again in another tab, refresh the CSRF token so typed drafts can be sent.
async function renewToken() {
  try {
    const response = await fetch(window.location.href, { headers: { Accept: "text/html" }, cache: "no-store" })
    if (response.headers.get("X-Signed-In-As") === "nobody" || !isForThisPage(response)) return
    const page = new DOMParser().parseFromString(await response.text(), "text/html")
    const token = page.querySelector("meta[name=csrf-token]")?.content
    if (!token) return
    meta("csrf-token").content = token
    document.querySelectorAll('input[name="authenticity_token"]').forEach(input => { input.value = token })
    document.querySelector(".signed-out-note")?.remove()
  } catch {} // Offline: the note stays, and the next return asks again.
}

// Whoever comes back to a tab asks too: the session may have ended meanwhile.
// Without an answer the page stays, as it was in sight all along. But it is hidden
// first unless the shared value names its member: not if it names another one,
// is missing, or cannot be read.
async function cameBack(event) {
  if (leaving || document.hidden || asking || !member()) return
  if (heard() !== member()) window.putAway()
  if (root.classList.contains("put-away")) {
    if (await showAgain()) renewToken()
    return
  }
  if (document.querySelector(".signed-out-note")) return renewToken()
  if (event?.type === "focus" && performance.now() - visibleAt < 100) return
  if (event?.type === "visibilitychange") visibleAt = performance.now()

  asking = true
  const answer = await askServer()
  asking = false
  if (leaving) return
  if (root.classList.contains("put-away")) return cameBack()
  if (answer !== "no" || document.querySelector(".signed-out-note")) return
  leave()
}
window.addEventListener("focus", cameBack)
document.addEventListener("visibilitychange", cameBack)

function saySignedOut() {
  if (document.querySelector(".signed-out-note")) return
  const link = Object.assign(document.createElement("a"), { href: meta("signed-in-as").dataset.signIn, target: "_blank", className: "button", textContent: "Sign in" })
  const note = build("div", "signed-out-note", "You are signed out. Sign in again to go on; what you typed is still here.", link)
  note.setAttribute("role", "alert")
  // An open dialog takes every press; what is outside it takes none.
  ;([ ...document.querySelectorAll("dialog[open]") ].pop() || document.body).append(note)
}

function sayUnknown() {
  if (document.querySelector(".put-away-note")) return
  const button = Object.assign(document.createElement("button"), { type: "button", className: "button button--primary", textContent: "Load the page again" })
  // One press, one load, also of a double click. But if that load hangs, press again.
  let last = -Infinity
  button.addEventListener("click", ({ timeStamp }) => {
    if (timeStamp - last < 500) return
    last = timeStamp
    window.location.reload()
  })
  const note = build("dialog", "put-away-note", "Could not check that you are still signed in. The page is hidden until that is known.", button)
  note.setAttribute("role", "alertdialog")
  note.setAttribute("aria-label", note.querySelector("p").textContent)
  // It stays until there is an answer, whatever closes it.
  note.addEventListener("close", () => { if (note.isConnected) note.showModal() })
  // A press beside the button would leave the focus on nothing.
  note.addEventListener("mousedown", (event) => { if (event.target !== button) event.preventDefault() })
  note.addEventListener("click", (event) => event.stopPropagation()) // Menus close on a click elsewhere in the page.
  // Above whatever dialog is open (which stays with what was typed there) and
  // inside any open popover so showModal() does not dismiss it.
  const home = [ ...document.querySelectorAll(":popover-open") ].pop() || document.body
  home.append(note)
  note.showModal()
  button.focus()
}

// Keys would still reach what is hidden, and the app's shortcuts. What a key does
// itself goes only to the note's button: Enter and Space, once if held down, and
// not at all if that began before the note was there. Every other key gives the
// button the focus, so Tab and Shift+Tab stay there and focus never rests on BODY.
let pressing = null
window.addEventListener("keydown", (event) => {
  const button = document.querySelector(".put-away-note button")
  if (!event.repeat) pressing = event.target === button ? event.key : null
  if (!root.classList.contains("put-away")) return

  event.stopImmediatePropagation()
  if (event.ctrlKey || event.metaKey || event.altKey || /^F\d/.test(event.key)) return
  const takes = event.repeat ? [ " " ] : [ "Enter", " " ]
  if (event.target !== button || pressing !== event.key || !takes.includes(event.key)) event.preventDefault()
  button?.focus()
}, true)

function build(tag, className, sentence, control) {
  const note = document.createElement(tag)
  note.className = className
  const text = document.createElement("p")
  text.textContent = sentence
  note.append(text, control)
  return note
}
