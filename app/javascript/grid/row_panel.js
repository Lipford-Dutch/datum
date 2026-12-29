import { panelStep } from "row_forms"

// The side panel that shows a row's page beside a grid, a board or a
// calendar: what those three do alike. Each opens and closes it its own way.

// The panel's parts, for the view a Stimulus controller starts.
export function panelParts(controller) {
  return {
    panel: controller.panelTarget, panelFrame: controller.panelFrameTarget, panelLink: controller.panelLinkTarget,
    panelTitle: controller.panelTitleTarget, panelClose: controller.panelCloseTarget,
    panelPrev: controller.hasPanelPrevTarget ? controller.panelPrevTarget : null,
    panelNext: controller.hasPanelNextTarget ? controller.panelNextTarget : null,
    panelPos: controller.hasPanelPosTarget ? controller.panelPosTarget : null
  }
}

// Escape in the panel closes it; J/K (when not typing in a field) or
// Alt+Up/Down steps to the previous or next row in view order (panelStep).
// The phone's list has no panel, so no closeRow or stepRow.
export function panelKey(event, view) {
  if (event.defaultPrevented) return
  if (event.key === "Escape") return view.closeRow?.()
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
