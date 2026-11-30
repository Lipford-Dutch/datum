// Linked rows: each by its title, as a chip that opens the row. A linked
// table the member may not view shows only how many ("2 rows you cannot
// see"), never a title; the server leaves the titles out. Copying gives the
// titles, which paste back as links by title.
const rowsWord = count => (count === 1 ? "1 row" : `${count.toLocaleString()} rows`)

export function hiddenText(count) {
  return `${rowsWord(count)} you cannot see`
}

function titles(value) {
  return (value?.rows || []).map(row => row.title || "Untitled")
}

export default {
  align: "start",
  editor: "link",
  draw(el, value) {
    if (!value) return
    if (value.trashed) {
      el.className += " grid-cell__note"
      el.textContent = value.trashed
      return
    }
    ;(value.rows || []).forEach(row => {
      const chip = document.createElement("a")
      chip.className = "chip chip--link"
      chip.href = `/pages/${row.id}`
      chip.tabIndex = -1
      chip.dataset.turboFrame = "_top"
      chip.textContent = row.title || "Untitled"
      el.append(chip)
    })
    const notes = []
    if (value.more) notes.push(`${value.more.toLocaleString()} more`)
    if (value.hidden) notes.push(hiddenText(value.hidden))
    if (notes.length) {
      const note = document.createElement("span")
      note.className = "grid-cell__note"
      note.textContent = (value.rows?.length ? " " : "") + notes.join(", ")
      el.append(note)
    }
  },
  text: value => titles(value).join(", "),
  input: value => (value?.rows || []).map(row => row.id)
}
