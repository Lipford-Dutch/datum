// Ticked or not: a box. No editor; Space (or a click) flips it.
export default {
  align: "center",
  editor: "toggle",
  draw(el, value) {
    const box = document.createElement("span")
    box.className = value ? "grid-check grid-check--ticked" : "grid-check"
    box.setAttribute("aria-hidden", "true")
    const word = document.createElement("span")
    word.className = "visually-hidden"
    word.textContent = value ? "Ticked" : "Not ticked"
    el.append(box, word)
  },
  text: value => (value ? "Yes" : ""),
  // A checkbox has two groups, never an empty one.
  groupName: value => (value ? "Ticked" : "Not ticked"),
  input: value => Boolean(value)
}
