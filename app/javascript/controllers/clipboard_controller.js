import { Controller } from "@hotwired/stimulus"

// Copies a link from a read-only input and says so on the button.
export default class extends Controller {
  static targets = [ "source", "button" ]

  async copy() {
    this.sourceTarget.select()
    try {
      await navigator.clipboard.writeText(this.sourceTarget.value)
      this.buttonTarget.textContent = "Copied"
    } catch {
      this.buttonTarget.textContent = "Press Ctrl+C to copy"
    }
  }
}
