import { element } from "grid/menu"
import { toast } from "toast"

// Text the grid could not save, given back to the member, mixed into Grid.
// Each has its own line under the grid, which stays until it is copied or
// dismissed, whatever the grid says meanwhile. Once the grid is gone (its page
// left), all of it is in one message on the page, which stays the same way.
export default {
  // sentence: why, as a whole sentence.
  giveBack(sentence, text) {
    if (this.leaving) return this.giveBackAfter(sentence, text)
    if (!text) return this.say(sentence)
    const line = element("p", { className: "grid-returned__line" }, `${sentence} Your text: “${text}”`)
    const button = (label, name, onclick) => element("button", { type: "button", className: "button button--quiet", text: label, "aria-label": name, onclick })
    if (navigator.clipboard) {
      line.append(" ", button("Copy your text", "Copy your text", () => navigator.clipboard.writeText(text).then(() => {
        line.remove()
        this.say("Your text is copied.")
      }, () => this.say("Your text could not be copied. Select it and copy it."))))
    }
    line.append(" ", button("Dismiss", "Dismiss this message", () => line.remove()))
    this.el.returned.append(line)
  },

  giveBackAfter(sentence, text) {
    if (!text) return
    this.left ||= { sentences: new Set(), texts: [] }
    this.left.sentences.add(sentence)
    this.left.texts.push(text)
    const all = this.left.texts.join("\n")
    this.left.close?.()
    this.left.close = toast(`${[ ...this.left.sentences ].join(" ")} Your text: “${all}”`,
      navigator.clipboard ? { label: "Copy your text", action: () => navigator.clipboard.writeText(all) } : null, { stays: true })
  },

  // The keys that follow go to no cell.
  leaveCells() {
    const place = this.el.returned.childElementCount ? this.el.returned : this.el.status
    place.tabIndex = -1
    place.focus({ preventScroll: true })
  }
}
