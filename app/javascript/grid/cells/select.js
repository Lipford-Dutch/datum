// Choices, drawn as chips. A value is a choice id (single) or a list of ids
// (multi); copying gives their names, which paste back by name.
function names(value, field) {
  const byId = new Map((field.options?.choices || []).map(choice => [ choice.id, choice.name ]))
  return [].concat(value ?? []).map(id => byId.get(id)).filter(Boolean)
}

function draw(el, value, field) {
  names(value, field).forEach(name => {
    const chip = document.createElement("span")
    chip.className = "chip"
    chip.textContent = name
    el.append(chip)
  })
}

export const singleSelect = {
  align: "start",
  editor: "choice",
  draw,
  text: (value, field) => names(value, field).join(", "),
  input: value => value ?? null
}

export const multiSelect = {
  ...singleSelect,
  editor: "choices",
  input: value => [].concat(value ?? [])
}
