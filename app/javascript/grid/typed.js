import { cellFor } from "grid/cells"
import { numberIn } from "grid/editors/input"
import { instant } from "clock"

// What was typed or pasted for a new row before it was there (HeldKeys), as
// the values to send. Answers { value, shown, problems }: value goes to the
// server (undefined: nothing to send), shown is what the cell shows until it
// answers (undefined when only the server can say), and problems are the
// texts that go back to the member, [{ sentence, text }].
//
// entry is one of
//   { text }                      a value typed over what was there
//   { text, pasted: true }        a cell of a paste
//   { flips, from, junk }         a checkbox turned over so many times, from
//                                 what the row has or from true or false
//   { texts, cleared }            names picked in a list that takes several,
//                                 one after the other, as its editor would
// now: what the row has in that field.
const TICKED = [ "true", "1", "yes", "y", "on", "checked", "ticked", "x" ] // as Field::Types::Checkbox
const EMPTY = [ "", "false", "0", "no", "n", "off", "unchecked" ]

// Whether a pick in this field's editor adds to what is there, and picking it again takes it out.
export function picks(field) {
  return [ "choices", "link" ].includes(cellFor(field).editor)
}

const same = (one, other) => one.trim().toLowerCase() === other.trim().toLowerCase()

// Picking what is there takes it out.
export function picked(texts, many = true) {
  return texts.reduce((list, text) => {
    const at = list.findIndex(other => same(other, text))
    return at >= 0 ? list.filter((_, k) => k !== at) : many ? [ ...list, text ] : [ text ]
  }, [])
}

export function pasteEntry(field, text) {
  if (cellFor(field).editor === "toggle") {
    const word = text.trim().toLowerCase()
    if (TICKED.includes(word)) return { flips: 0, from: true }
    if (EMPTY.includes(word)) return { flips: 0, from: false }
  }
  return { text, pasted: true }
}

export function clearedEntry(field) {
  if (cellFor(field).editor === "toggle") return { flips: 0, from: false }
  return picks(field) ? { texts: [], cleared: true } : { text: "" }
}

export function isTicked({ flips, from }, now) {
  return (from ?? Boolean(now)) !== (flips % 2 === 1)
}

// An entry's text, to show and to give back.
export function textOf({ text, texts, junk }) {
  return text ?? (texts ? texts.join(", ") : junk ?? "")
}

export function typedValue(field, entry, now, members) {
  const { editor } = cellFor(field)
  if (editor === "toggle") return toggled(field, entry, now)
  if (entry.texts) return editor === "link" ? linked(field, entry, now) : chosen(field, entry, now)

  const text = entry.text.trim()
  if (text === "") return { value: "", shown: null }
  if ([ "text", "long_text" ].includes(editor)) return { value: entry.text, shown: text }
  if (editor === "number") return { value: entry.text, shown: numberIn(text, field) }
  if (editor === "date") return { value: entry.text, shown: dateIn(text, field) }
  if (![ "choice", "choices", "person" ].includes(editor)) return { value: entry.text }

  const options = editor === "person" ? [ ...members.values() ].filter(member => member.active) : field.options?.choices || []
  if (entry.pasted) {
    if (editor === "person") return { value: entry.text }
    const names = editor === "choice" || options.some(({ name }) => same(name, text)) ? [ text ] : text.split(",").filter(name => name.trim())
    const ids = names.map(name => options.find(option => same(option.name, name))?.id)
    return { value: entry.text, shown: ids.includes(undefined) ? undefined : editor === "choice" ? ids[0] : inOrder(ids, options) }
  }
  const { id, problem } = named(field, options, entry.text)
  if (problem) return { problems: [ problem ] }
  return id === undefined ? { value: entry.text } : { value: id, shown: id }
}

// The name that is exactly the text, else the only one that has it in it;
// one of several is not guessed.
function named(field, options, text) {
  const exact = options.filter(({ name }) => same(name, text))
  const found = exact.length ? exact : options.filter(({ name }) => name.toLowerCase().includes(text.trim().toLowerCase()))
  if (found.length > 1) return { problem: { sentence: `Not saved: more than one name in ${field.name} matches.`, text } }
  return { id: found[0]?.id }
}

function inOrder(ids, options) {
  return options.map(({ id }) => id).filter(id => ids.includes(id))
}

function toggled(field, entry, now) {
  const problems = entry.junk ? [ { sentence: `Not saved: ${field.name} is ticked with Space.`, text: entry.junk } ] : []
  if (entry.pasted) return { value: entry.text, problems }
  if (entry.flips === undefined) return { problems }
  const value = isTicked(entry, now)
  return { value, shown: value, problems }
}

function chosen(field, { texts, cleared }, now) {
  const options = field.options?.choices || []
  const problems = [], unknown = []
  const ids = new Set(cleared ? [] : now)
  texts.forEach(text => {
    const { id, problem } = named(field, options, text)
    if (problem) problems.push(problem)
    else if (id === undefined) unknown.push(text)
    else if (!ids.delete(id)) ids.add(id)
  })
  // A name that is no choice: the server refuses the lot, and it is given back.
  if (unknown.length) return { value: [ ...ids, ...unknown ], problems }
  if (problems.length === texts.length && !cleared) return { problems }
  const value = inOrder([ ...ids ], options)
  return { value, shown: value, problems }
}

// Rows by title, which only the server can look up.
function linked(field, { texts, cleared }, now) {
  if (texts.length === 0) return cleared ? { value: [], shown: null } : {}
  const many = field.options?.many !== false
  const there = cleared || !now ? [] : now.rows || []
  const names = picked(texts, many)
  const problem = sentence => ({ problems: [ { sentence: `Not saved: ${sentence}`, text: names.join(", ") } ] })
  if (!cleared && (now?.hidden || now?.more)) return problem(`${field.name} has more rows than are shown here. Open the row to change them.`)

  const kept = there.filter(row => !names.some(name => same(row.title || "", name)))
  const added = names.filter(name => !there.some(row => same(row.title || "", name)))
  if (added.length === 1 && (kept.length === 0 || !many)) return { value: added[0] }
  if (added.some(name => /^\s*\d+\s*$/.test(name))) return problem(`${field.name} takes a number as a row's name only on its own.`)
  return { value: [ ...kept.map(row => row.id), ...added ] }
}

const DATE = /^(\d{4}-\d{2}-\d{2})(?:[T ](\d{2}:\d{2})(:\d{2})?)?$/i

function dateIn(text, field) {
  const [ , day, time, seconds = ":00" ] = text.match(DATE) || []
  if (!day) return undefined
  if (field.options?.include_time !== true) return day
  return instant(`${day}T${time || "00:00"}${seconds}`) ?? undefined
}
