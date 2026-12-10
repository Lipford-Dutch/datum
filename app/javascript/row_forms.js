import { confirm } from "confirm"
import { carryRowForm } from "carry"

// The row open in a side panel saves each field as it changes
// (row_form_controller.js). Before the panel closes or shows another row,
// what is still on its way is waited for, so nothing typed is lost.
const formIn = frame => frame?.querySelector("form#row_values")?.rowForm

// Whether the panel may let go of its row: everything is saved, or the
// member chose to leave what could not be.
export async function leaveRow(frame) {
  const form = formIn(frame)
  if (!form || await form.settle()) return true
  const yes = await confirm(`Close without saving? ${form.problems}`, { action: "Close without saving" })
  if (yes) form.abandon()
  return yes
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
