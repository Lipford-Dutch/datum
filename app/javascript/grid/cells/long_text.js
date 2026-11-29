// Text over several lines: the cell shows it on one line; the editor grows.
export default {
  align: "start",
  editor: "long_text",
  draw(el, value) {
    el.textContent = (value ?? "").replace(/\s*\n\s*/g, " ")
  },
  text: value => value ?? "",
  input: value => value ?? ""
}
