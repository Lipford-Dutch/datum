import { patchView } from "grid/view_patch"
import { DROPPED } from "grid/private_view"

// This member's own changes to a view, mixed into the phone's list (RowList)
// and the board and calendar (LayoutHost), which each have readAgain(). The
// grid keeps its own: it lays itself out again and keeps an open editor.
export default {
  syncSavedView(savedView, fields = this.fields) {
    const dropped = this.privateView.sync(savedView, fields)
    this.view = this.privateView.effective
    this.updateExport()
    if (dropped) this.say(DROPPED)
  },

  // The view's "Export this view to CSV" link exports it as this member has
  // it: their own filters and sorts, as the grid's does.
  updateExport() {
    if (this.element.classList.contains("grid--embedded")) return
    const link = document.querySelector(`.view-export a[href*="/views/${this.view.id}/export"]`)
    if (!link) return
    link.dataset.saved ||= link.getAttribute("href")
    const params = this.privateView.appendParams(new URLSearchParams())
    link.setAttribute("href", params.size ? `${link.dataset.saved}?${params}` : link.dataset.saved)
  },

  applyPrivate(patch) {
    this.unpin?.()
    const changed = this.privateView.apply(patch, this.fields)
    this.view = this.privateView.effective
    this.updateExport()
    this.toolbar.render()
    if (changed) this.readAgain()
  },

  resetPrivate() {
    if (!this.privateView.active) return
    this.unpin?.()
    this.privateView.reset()
    this.view = this.privateView.effective
    this.updateExport()
    this.say("Reset to the shared view.")
    this.toolbar.render()
    this.readAgain()
  },

  async savePrivate() {
    if (!this.editable || !this.privateView.active) return
    this.unpin?.()
    const patch = this.privateView.savePatch()
    if (Object.keys(patch).length === 0) return this.resetPrivate()
    this.say("Saving for everyone…")
    const answer = await patchView(this.tableId, this.view.id, patch, { left: () => this.closed })
    if (this.closed) return answer
    if (!answer.ok) {
      this.say(`The view is not saved: ${answer.errors.join(" ")}`)
      return answer
    }
    this.privateView.reset()
    this.syncSavedView(answer.data.view, this.fields)
    this.say("Saved for everyone.")
    this.toolbar.render()
    this.readAgain()
    return answer
  },

  // The fields or this view changed elsewhere: read both again.
  async reloadShape() {
    const answer = await this.read(`/pages/${this.tableId}/views/${this.view.id}.json`)
    if (!answer.ok || this.closed) return
    this.fields = answer.data.fields
    this.syncSavedView(answer.data.view, this.fields)
    this.toolbar.render()
    this.readAgain()
  }
}
