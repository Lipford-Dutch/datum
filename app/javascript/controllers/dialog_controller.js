import { Controller } from "@hotwired/stimulus"

// Opens and closes a <dialog>. Escape closes it too (the browser does that).
export default class extends Controller {
  static targets = [ "dialog" ]

  open() {
    this.dialogTarget.showModal()
  }

  close() {
    this.dialogTarget.close()
  }
}
