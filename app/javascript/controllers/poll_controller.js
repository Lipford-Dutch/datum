import { Controller } from "@hotwired/stimulus"

// Loads a Turbo Frame again from url every few seconds while this element
// is in it (an import's progress): the frame's new content leaves this
// controller out once there is nothing left to wait for, which stops it.
export default class extends Controller {
  static values = { frame: String, url: String, every: { type: Number, default: 2000 } }

  connect() {
    this.timer = setTimeout(() => {
      const frame = document.getElementById(this.frameValue)
      if (!frame) return
      frame.src ? frame.reload() : (frame.src = this.urlValue)
    }, this.everyValue)
  }

  disconnect() {
    clearTimeout(this.timer)
  }
}
