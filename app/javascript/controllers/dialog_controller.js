import { Controller } from "@hotwired/stimulus"

// Opens and closes a <dialog>. Escape closes it too (the browser does that).
// A frame target loads its data-src the first time the dialog opens. It is an
// eager frame given its src then, not a lazy one: Turbo ignores a link clicked
// in a lazy frame between its first content appearing and the end of that
// render (two repaints later), so a quick click there did nothing.
export default class extends Controller {
  static targets = [ "dialog", "frame" ]

  open() {
    this.dialogTarget.showModal()
    for (const frame of this.frameTargets) {
      if (!frame.getAttribute("src")) frame.src = frame.dataset.src
    }
  }

  close() {
    this.dialogTarget.close()
  }
}
