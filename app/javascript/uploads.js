// The largest file the workspace takes (the page's head says it), checked
// here so a member hears at once; the server refuses one over it anyway.
const limit = () => Number(document.querySelector('meta[name="datum-max-upload-mb"]')?.content) || null

// The sentence to show for files that are too large, or null.
export function tooLarge(files) {
  const megabytes = limit()
  if (!megabytes) return null
  const over = [ ...files ].filter(file => file.size > megabytes * 1024 * 1024)
  if (!over.length) return null
  return `${over.map(file => file.name).join(", ")} ${over.length === 1 ? "is" : "are"} larger than ${megabytes} MB, the most this workspace takes.`
}
