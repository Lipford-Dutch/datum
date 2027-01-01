// Post and Save replace just the form or its comment. Other members get
// only a reload of the activity list. Leave focus alone if it has moved on.
const EDIT_LINK = ".comment > .comment__actions > a[data-turbo-frame]"
const focusIfLost = element => {
  if (document.activeElement === document.body) element?.focus()
}

document.addEventListener("turbo:before-stream-render", ({ target: stream, detail }) => {
  if (stream.action !== "replace" || !stream.target?.startsWith("comment_")) return
  const { render } = detail
  detail.render = async message => {
    await render(message)
    const replacement = document.getElementById(stream.target)
    if (replacement?.matches("form.comment-form:not(:has([role=alert]))")) {
      replacement.addEventListener("lexxy:initialize", ({ target }) => focusIfLost(target), { once: true })
    } else {
      focusIfLost(replacement?.querySelector(EDIT_LINK))
    }
  }
})

// Cancel loads the comment back into its own frame.
document.addEventListener("turbo:frame-render", ({ target }) => {
  if (target.matches("turbo-frame.comment")) focusIfLost(target.querySelector(EDIT_LINK))
})

// A page's activity list is loaded again whenever something in it changes. A
// comment open for editing in it stays as it is, never taken out of the page,
// so its text, the cursor and undo stay too: the new list is put around it.
const EDITED = "turbo-frame.comment:has(form.comment-form)"

document.addEventListener("turbo:before-frame-render", event => {
  const list = event.target
  if (!list.id.startsWith("activity_list_")) return
  const { render } = event.detail
  event.detail.render = (current, next) => {
    const edited = [ ...current.querySelectorAll(EDITED) ].map(comment => comment.id)
    // The signal from Save can arrive after its answer focused Edit.
    const focused = current.querySelector(`${EDIT_LINK}:focus`)?.closest(".comment")
    // One further down than the new list goes: the list as it is, until then.
    if (edited.some(id => !within(next, id))) return whenEdited(list, () => list.reload())
    if (edited.length) around(current, next, edited)
    else render(current, next)
    if (focused) focusIfLost(within(current, focused.id)?.querySelector(EDIT_LINK))
  }
})

const within = (place, id) => place.querySelector(`#${CSS.escape(id)}`)

// Makes current's children those of next, except the edited comments and what holds them.
function around(current, next, edited) {
  const kept = [ ...current.children ].map(child => {
    const ids = edited.filter(id => child.id === id || within(child, id))
    return ids.length && { child, ids, to: [ ...next.children ].find(other => other.id === ids[0] || within(other, ids[0])) }
  }).filter(Boolean)
  const stay = kept.map(({ child }) => child)
  ;[ ...current.childNodes ].forEach(node => { if (!stay.includes(node)) node.remove() })
  for (const node of [ ...next.childNodes ]) {
    const place = kept.find(({ to }) => to === node)
    if (!place) current.insertBefore(node, kept.find(({ passed }) => !passed)?.child || null)
    else {
      place.passed = true
      if (!edited.includes(place.child.id)) around(place.child, node, place.ids)
    }
  }
}

const waiting = new WeakSet()

function whenEdited(list, then) {
  if (waiting.has(list)) return
  waiting.add(list)
  const observer = new MutationObserver(() => {
    if (list.querySelector(EDITED)) return
    observer.disconnect()
    waiting.delete(list)
    then()
  })
  observer.observe(list, { childList: true, subtree: true })
}
