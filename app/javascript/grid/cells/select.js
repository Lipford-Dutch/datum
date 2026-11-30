// Choices, drawn as chips in their colors. A value is a choice id (single)
// or a list of ids (multi); copying gives their names, which paste back by name.
function chosen(value, field) {
  const byId = new Map((field.options?.choices || []).map(choice => [ choice.id, choice ]))
  return [].concat(value ?? []).map(id => byId.get(id)).filter(Boolean)
}

function names(value, field) {
  return chosen(value, field).map(choice => choice.name)
}

// A choice as a chip: its color's fill (gray when it has none), its name on it.
export function choiceChip(choice) {
  const chip = document.createElement("span")
  chip.className = `chip chip--option chip--${choice.color || "gray"}`
  chip.textContent = choice.name
  return chip
}

function draw(el, value, field) {
  chosen(value, field).forEach(choice => el.append(choiceChip(choice)))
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
