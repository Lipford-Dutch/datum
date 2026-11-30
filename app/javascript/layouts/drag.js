// Dragging with the pointer (mouse, pen or touch), for board cards and
// calendar entries. With a mouse or pen a press becomes a drag once the
// pointer has moved a few pixels, so a click still opens the row. With a
// finger the drag starts after a press held still for HOLD ms, so a plain
// swipe still scrolls the column or the page; once it has started, the
// page neither scrolls nor takes the gesture (a back swipe never leaves the
// page). While dragging, a copy of the item follows the pointer; over(x, y)
// is asked where it would land (and may draw a marker), and drop(target) is
// called on release over a target. Escape cancels. host.dragging is true
// while a drag is on.
const THRESHOLD = 5 // pixels a mouse moves before a press is a drag
const HOLD = 400 // ms a finger is held still before it drags
const STILL = 8 // pixels a held finger may wander

export function startDrag(event, { host, item, over, drop, done }) {
  if (event.button !== 0 || !host.editable) return
  const touch = event.pointerType === "touch"
  const startX = event.clientX, startY = event.clientY
  let ghost = null, target = null, last = { clientX: startX, clientY: startY }
  let holding = touch && setTimeout(() => {
    holding = null
    begin()
    follow(last)
  }, HOLD)

  const begin = () => {
    host.dragging = true
    const rect = item.getBoundingClientRect()
    ghost = item.cloneNode(true)
    ghost.classList.add("drag-ghost")
    ghost.removeAttribute("id")
    ghost.setAttribute("aria-hidden", "true")
    ghost.style.width = `${rect.width}px`
    document.body.append(ghost)
    item.classList.add("is-dragged")
    document.documentElement.classList.add("is-dragging")
  }
  const follow = moved => {
    ghost.style.left = `${moved.clientX + 8}px`
    ghost.style.top = `${moved.clientY + 8}px`
    target = over(moved.clientX, moved.clientY)
  }
  const move = moved => {
    last = moved
    const distance = Math.hypot(moved.clientX - startX, moved.clientY - startY)
    if (!ghost) {
      if (touch) return distance > STILL && finish(true) // a swipe: the browser scrolls
      if (distance < THRESHOLD) return
      begin()
    }
    moved.preventDefault()
    follow(moved)
  }
  // Once a touch drag has started the page must not scroll or navigate.
  const hold = touched => {
    if (ghost && touched.cancelable) touched.preventDefault()
  }
  const finish = cancelled => {
    clearTimeout(holding)
    document.removeEventListener("pointermove", move)
    document.removeEventListener("pointerup", up)
    document.removeEventListener("pointercancel", cancel)
    document.removeEventListener("touchmove", hold)
    document.removeEventListener("contextmenu", menu, true)
    document.removeEventListener("keydown", key, true)
    if (!ghost) return
    ghost.remove()
    item.classList.remove("is-dragged")
    document.documentElement.classList.remove("is-dragging")
    // The click that follows a drag must not open the row.
    const swallow = click => { click.stopPropagation(); click.preventDefault() }
    item.addEventListener("click", swallow, { capture: true, once: true })
    setTimeout(() => item.removeEventListener("click", swallow, { capture: true }))
    host.dragging = false
    done?.()
    if (!cancelled && target) drop(target)
    else host.release()
  }
  const up = () => finish(false)
  const cancel = () => finish(true) // the browser took the gesture (a scroll)
  const menu = shown => touch && shown.preventDefault() // a long press is ours, not the browser's menu
  const key = pressed => {
    if (pressed.key !== "Escape") return
    pressed.preventDefault()
    pressed.stopPropagation()
    finish(true)
  }
  document.addEventListener("pointermove", move)
  document.addEventListener("pointerup", up)
  document.addEventListener("pointercancel", cancel)
  document.addEventListener("touchmove", hold, { passive: false })
  document.addEventListener("contextmenu", menu, true)
  document.addEventListener("keydown", key, true)
}
