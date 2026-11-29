// One line of text (and URL, email and phone, which read the same).
export default {
  align: "start",
  editor: "text",
  draw(el, value) {
    el.textContent = value ?? ""
  },
  text: value => value ?? "",
  input: value => value ?? ""
}
