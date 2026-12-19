import { Controller } from "@hotwired/stimulus"

// Opens and closes a <dialog>. Escape closes it too (the browser does that).
// A frame target loads its data-src the first time the dialog opens. It is an
// eager frame given its src then, not a lazy one: Turbo ignores a link clicked
// in a lazy frame between its first content appearing and the end of that
// render (two repaints later), so a quick click there did nothing.
export default class extends Controller {
  static targets = [ "dialog", "frame" ]

  open(event) {
    const id = event?.params?.id
    const dialog = id ? document.getElementById(id) : this.dialogTarget
    if (!dialog) return
    dialog.showModal()
    for (const frame of this.frameTargets) {
      if (dialog.contains(frame) && !frame.getAttribute("src")) frame.src = frame.dataset.src
    }
  }

  close(event) {
    const dialog = event?.target?.closest?.("dialog") || this.dialogTarget
    dialog?.close()
  }
}
