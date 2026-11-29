// Numbers, right-aligned in tabular figures. What a cell shows is grouped
// in thousands; what it copies is plain digits, which paste back exactly.
// A number is never sent as a JavaScript float: the editor sends the text
// typed, and the server's cast decides.
export function plain(value, field) {
  if (value === null || value === undefined) return ""
  const decimals = field.options?.decimals
  return decimals === null || decimals === undefined ? String(value) : Number(value).toFixed(decimals)
}

export function grouped(value, field) {
  const digits = plain(value, field)
  if (digits === "" || /e/i.test(digits)) return digits
  const [ whole, fraction ] = digits.split(".")
  const sign = whole.startsWith("-") ? "-" : ""
  const withCommas = whole.replace("-", "").replace(/\B(?=(\d{3})+(?!\d))/g, ",")
  return sign + withCommas + (fraction === undefined ? "" : `.${fraction}`)
}

const base = {
  align: "end",
  editor: "number",
  numeric: true,
  draw(el, value, field) {
    el.textContent = grouped(value, field)
  },
  text: (value, field) => plain(value, field),
  input: (value, field) => plain(value, field)
}

export const number = base

export const currency = {
  ...base,
  draw(el, value, field) {
    if (value === null || value === undefined) return
    const digits = grouped(value, field)
    const symbol = field.options?.symbol ?? "$"
    el.textContent = digits.startsWith("-") ? `-${symbol}${digits.slice(1)}` : `${symbol}${digits}`
  }
}

export const percent = {
  ...base,
  draw(el, value, field) {
    if (value !== null && value !== undefined) el.textContent = `${grouped(value, field)}%`
  },
  text: (value, field) => (value === null || value === undefined ? "" : `${plain(value, field)}%`)
}

export const autonumber = { ...base, editor: null }
