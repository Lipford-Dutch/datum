import { send } from "grid/api"
import { confirm } from "confirm"

const QUESTION = "Save for everyone? This view has a public link: anyone with it will see this change."

// Saves settings of a view (#129). The server refuses a change that anyone
// with the view's public link would see unless the member confirmed it:
// then the member is asked here, and the change is sent again with
// confirm_public. confirmed: they were asked already. left answers true once
// the member left the view: the question would open on the page they went to,
// so it is not asked and the change is not made. Answers as send does.
export async function patchView(tableId, viewId, patch, { confirmed = false, left } = {}) {
  const url = `/pages/${tableId}/views/${viewId}`
  const answer = await send("PATCH", url, confirmed ? { view: patch, confirm_public: true } : { view: patch })
  if (answer.status !== 422 || !answer.data.confirm_public || left?.()) return answer
  if (!await confirm(QUESTION, { action: "Save for everyone", danger: false })) {
    return { ...answer, errors: [ "Its public link stays as it was." ] }
  }
  return send("PATCH", url, { view: patch, confirm_public: true })
}
