// Tab-separated text, as spreadsheets copy and paste it: a value holding a
// tab, a line break or a quote is wrapped in quotes, with quotes doubled.
export function toTsv(lines) {
  return lines.map(values => values.map(quote).join("\t")).join("\n")
}

function quote(text) {
  const value = text ?? ""
  return /[\t\n\r"]/.test(value) ? `"${value.replace(/"/g, '""')}"` : value
}

export function fromTsv(text) {
  const lines = []
  let values = [], value = "", quoted = false, i = 0
  const source = text.replace(/\r\n?/g, "\n").replace(/\n$/, "")
  while (i < source.length) {
    const char = source[i]
    if (quoted) {
      if (char === '"' && source[i + 1] === '"') { value += '"'; i += 2; continue }
      if (char === '"') { quoted = false; i++; continue }
      value += char
    } else if (char === '"' && value === "") {
      quoted = true
    } else if (char === "\t") {
      values.push(value); value = ""
    } else if (char === "\n") {
      values.push(value); lines.push(values); values = []; value = ""
    } else {
      value += char
    }
    i++
  }
  values.push(value)
  lines.push(values)
  return lines
}
