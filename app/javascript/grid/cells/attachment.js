// Files: how many, and the first image small. The panel editor adds and
// removes them. Copying gives the file names (files themselves do not paste).
// Something in the list that is not text is no file, and is passed over.
export function filesOf(value, row) {
  return [].concat(value ?? []).filter(id => typeof id === "string").map(id => ({ id, ...(row?.files?.[id] || { name: "File" }) }))
}

export default {
  align: "start",
  editor: "attachment",
  draw(el, value, field, ctx, row) {
    const files = filesOf(value, row)
    if (files.length === 0) return
    const image = files.find(file => file.thumbnail)
    if (image) {
      const img = document.createElement("img")
      img.className = "grid-thumbnail"
      img.src = image.thumbnail
      img.alt = ""
      img.loading = "lazy"
      el.append(img)
    }
    el.append(document.createTextNode(files.length === 1 ? "1 file" : `${files.length} files`))
  },
  text: (value, field, ctx, row) => filesOf(value, row).map(file => file.name).join(", "),
  input: value => [].concat(value ?? [])
}
