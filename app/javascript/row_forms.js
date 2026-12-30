import { carryRowForm } from "carry"
import { mayLeave } from "leaving"

// The row open in a side panel saves each field as it changes
// (row_form_controller.js). Before the panel closes or shows another row,
// what is still on its way is waited for, so nothing typed is lost.
const formIn = frame => frame?.querySelector("form#row_values")?.rowForm

// Whether the panel may let go of its row: its fields and notes are saved, or
// the member chose to leave what could not be.
export function leaveRow(frame) {
  return mayLeave(frame, "Close without saving?", "Close without saving")
}

// The layout is changing and the panel goes, whatever is in it: the row's
// id, to open as its page, or null when no form was open. What would not
// save goes along to that page (carry.js).
export async function settleRow(frame) {
  const form = formIn(frame)
  if (!form) return null
  if (!(await form.settle())) carryRowForm(frame)
  form.abandon()
  return form.rowValue
}

// Which way a key pressed in the open row panel steps through the rows: -1,
// 1, or 0 for none. Alt+Up and Alt+Down anywhere in it; K and J when not
// typing in a field. Plain Up and Down are left to the panel, which scrolls.
export function panelStep(event) {
  if (event.ctrlKey || event.metaKey || event.shiftKey) return 0
  if (event.altKey) return { ArrowUp: -1, ArrowDown: 1 }[event.key] || 0
  if (event.target?.closest?.("input, textarea, select, [contenteditable='true'], lexxy-editor")) return 0
  return { k: -1, j: 1 }[event.key.toLowerCase()] || 0
}
