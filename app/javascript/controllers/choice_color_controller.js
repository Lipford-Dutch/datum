import { Controller } from "@hotwired/stimulus"

// A choice's color select: the chip beside it takes the color chosen.
export default class extends Controller {
  static targets = [ "chip" ]

  show(event) {
    const chip = this.chipTarget
    chip.className = chip.className.replace(/\bchip--(?!option\b)[a-z]+\b/, `chip--${event.target.value}`)
  }
}
