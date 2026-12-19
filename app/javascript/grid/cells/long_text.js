// Text over several lines: one line in compact mode, wrapped lines in medium/tall modes.
export default {
  align: "start",
  editor: "long_text",
  draw(el, value, _field, ctx) {
    const text = value ?? ""
    el.textContent = ctx?.wrapped ? text : text.replace(/\s*\n\s*/g, " ")
  },
  text: value => value ?? "",
  input: value => value ?? ""
}
