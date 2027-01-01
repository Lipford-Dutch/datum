import { panelStep } from "row_forms"

export const ROW_UNREAD = "The row could not be opened. Check the connection and try again."

// The side panel that shows a row's page beside a grid, a board or a
// calendar: what those three do alike. Each opens and closes it its own way.

// The panel's parts, for the view a Stimulus controller starts.
export function panelParts(controller) {
  return {
    panel: controller.panelTarget, panelFrame: controller.panelFrameTarget, panelLink: controller.panelLinkTarget,
    panelTitle: controller.panelTitleTarget, panelClose: controller.panelCloseTarget,
    panelHold: controller.hasPanelHoldTarget ? controller.panelHoldTarget : null,
    panelAnnounce: controller.hasPanelAnnounceTarget ? controller.panelAnnounceTarget : null,
    panelPrev: controller.hasPanelPrevTarget ? controller.panelPrevTarget : null,
    panelNext: controller.hasPanelNextTarget ? controller.panelNextTarget : null,
    panelPos: controller.hasPanelPosTarget ? controller.panelPosTarget : null
  }
}

// Escape in the panel closes it; J/K (when not typing in a field) or
// Alt+Up/Down steps to the previous or next row in view order (panelStep).
// The phone's list has no panel, so no closeRow or stepRow. On the panel's
// name, where the focus goes from a field when the next row is asked for
// (showRow), what is typed on does nothing, here or on the page.
export function panelKey(event, view) {
  if (event.defaultPrevented) return
  if (event.key === "Escape") {
    event.preventDefault() // or it would close the question it asks, too
    return view.closeRow?.()
  }
  const typed = event.key.length === 1 && !event.ctrlKey && !event.metaKey && !event.altKey
  if (typed && (event.target === view.el.panelTitle || event.target === view.el.panelHold)) return event.stopPropagation()
  const by = panelStep(event)
  if (by) { event.preventDefault(); view.stepRow?.(by) }
}

// "3 of 40", and which way there is a row to step to. index: the open row's
// place in the view; undefined or -1 when it is not in it.
export function showPlace({ panel, panelPrev, panelNext, panelPos }, index, total) {
  if (!panel || panel.hidden || !panelPrev || !panelNext) return
  const placed = index !== undefined && index >= 0 && total > 0
  panelPrev.disabled = !placed || index <= 0
  panelNext.disabled = !placed || index >= total - 1
  if (panelPos) panelPos.textContent = placed ? `${index + 1} of ${total.toLocaleString()}` : ""
}

// Focus on a step button that has just been disabled goes to Close.
export function focusClose({ panel, panelClose }) {
  if (document.activeElement?.disabled && panel.contains(document.activeElement)) panelClose.focus()
}

// Shows a row's page in the panel. Each is loaded into a frame of its own, so
// an earlier row's late answer has nowhere to be drawn. The row shown before
// stays in sight until the new one is there, but takes no input, and the panel
// goes by its name until then. failed is told the row still shown, if any, when
// the page could not be read.
export function showRow(el, id, title, failed) {
  const { panel, panelFrame: old } = el
  const fresh = blank(old)
  const label = title?.trim() ? title : "Untitled"
  const stepping = Boolean(el.shownRow || el.comingFrame)
  const name = text => {
    el.panelTitle.textContent = text
    el.panelLink.href = `/pages/${id}`
  }
  const done = () => {
    panel.removeAttribute("aria-busy")
    el.comingFrame = null
  }
  const shown = () => {
    done()
    if (el.panelFrame !== fresh) old.remove()
    fresh.hidden = false
    el.panelFrame = fresh
    el.shownRow = id
    const opened = frameLabel(fresh, label)
    name(opened)
    panel.scrollTop = 0 // each row starts at the top
    if (el.status?.textContent === ROW_UNREAD) el.status.replaceChildren() // no longer so
    if (el.panelHold && document.activeElement === el.panelHold) {
      el.panelTitle.focus({ preventScroll: true })
    } else if (stepping && el.panelAnnounce) {
      el.panelAnnounce.textContent = opened
    }
  }
  const refused = event => {
    if (event.target !== fresh || el.comingFrame !== fresh) return
    event.preventDefault()
    done()
    if (el.panelFrame !== fresh) fresh.remove()
    el.panelFrame.inert = false
    failed(el.shownRow)
  }

  el.panelAnnounce?.replaceChildren()
  if (el.comingFrame !== old) el.comingFrame?.remove()
  el.comingFrame = fresh
  if (el.shownRow) {
    if (old.contains(document.activeElement)) (el.panelHold || el.panelTitle).focus({ preventScroll: true })
    old.inert = true
    fresh.hidden = true
    old.after(fresh)
  } else {
    old.replaceWith(fresh)
    el.panelFrame = fresh
    name(label)
  }
  panel.setAttribute("aria-busy", "true")
  fresh.addEventListener("turbo:before-frame-render", event => {
    if (event.target !== fresh || el.comingFrame !== fresh) return
    const { render } = event.detail
    event.detail.render = (...frames) => {
      render(...frames)
      if (el.comingFrame === fresh) shown()
    }
  })
  fresh.addEventListener("turbo:frame-missing", refused)
  fresh.addEventListener("turbo:fetch-request-error", refused)
  fresh.src = `/pages/${id}`
}

// Nothing in the panel, and nothing on its way to it.
export function emptyPanel(el) {
  const fresh = blank(el.panelFrame)
  if (el.comingFrame !== el.panelFrame) el.comingFrame?.remove()
  el.panelFrame.replaceWith(fresh)
  Object.assign(el, { panelFrame: fresh, comingFrame: null, shownRow: null })
  el.panelAnnounce?.replaceChildren()
  el.panel.removeAttribute("aria-busy")
}

function frameLabel(frame, fallback) {
  const rendered = frame.querySelector("[data-row-name]")?.dataset.rowName
  return rendered?.trim() ? rendered : fallback
}

function blank(frame) {
  const fresh = frame.cloneNode(false)
  ;[ "src", "complete", "busy", "aria-busy", "inert", "hidden" ].forEach(name => fresh.removeAttribute(name))
  return fresh
}
