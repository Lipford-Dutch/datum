// THROWAWAY PROTOTYPE. Variant A: a hand-written virtual grid in plain JS,
// the shape a Stimulus controller would take. Rows come from the server in
// blocks; only the rows on screen exist in the DOM.
const ROW_H = 32, BLOCK = 200, BUFFER = 8

export async function mount(root, fields, setStat) {
  const widths = fields.map((_, i) => (i === 0 ? 220 : 140))
  const totalW = widths.reduce((a, b) => a + b, 0)
  const state = { total: 0, sort: null, dir: "asc", q: "", gen: 0, active: { r: 0, c: 0 } }
  let blocks = new Map(), byId = new Map(), rendered = new Map(), editor = null

  root.innerHTML = `<div class="hg" tabindex="0"><div class="hg-head"></div><div class="hg-body"></div></div>`
  const scroller = root.firstChild, head = scroller.children[0], body = scroller.children[1]
  head.style.width = body.style.width = totalW + "px"
  fields.forEach((f, i) => {
    const h = document.createElement("div")
    h.textContent = f.name
    h.style.width = widths[i] + "px"
    if (i === 0) h.className = "first"
    h.onclick = () => { state.dir = state.sort === f.id && state.dir === "asc" ? "desc" : "asc"; state.sort = f.id; reset() }
    head.append(h)
  })

  function format(f, v) {
    if (v == null) return ""
    if (f.type === "currency") return "$" + Number(v).toLocaleString(undefined, { minimumFractionDigits: 2 })
    if (f.type === "checkbox") return v ? "✓" : ""
    if (Array.isArray(v)) return v.join(", ")
    return String(v)
  }
  const isNum = f => f.type === "number" || f.type === "currency"

  async function load(b) {
    const gen = state.gen, t = performance.now()
    const p = new URLSearchParams({ offset: b * BLOCK, limit: BLOCK, q: state.q, dir: state.dir })
    if (state.sort) p.set("sort", state.sort)
    const data = await (await fetch("/rows?" + p)).json()
    if (gen !== state.gen) return
    state.total = data.total
    blocks.set(b, data.rows)
    data.rows.forEach((row, i) => byId.set(row.id, b * BLOCK + i))
    body.style.height = state.total * ROW_H + "px"
    setStat(`${state.total.toLocaleString()} rows · block of ${BLOCK}: database ${data.db_ms} ms, round trip ${Math.round(performance.now() - t)} ms · ${rendered.size} rows in the DOM`)
    for (const [i, el] of rendered) if (Math.floor(i / BLOCK) === b) fill(el, i)
  }

  function rowAt(i) {
    const b = Math.floor(i / BLOCK), rows = blocks.get(b)
    if (rows === undefined) { blocks.set(b, null); load(b) }
    return rows ? rows[i - b * BLOCK] : null
  }

  function fill(el, i) {
    const row = rowAt(i)
    el.classList.toggle("loading", !row)
    for (let c = 0; c < fields.length; c++) {
      const cell = el.children[c]
      cell.textContent = row ? format(fields[c], row.vals[fields[c].id]) : "…"
      cell.classList.toggle("active", state.active.r === i && state.active.c === c)
    }
  }

  function makeRow(i) {
    const el = document.createElement("div")
    el.className = "hg-row"
    el.style.width = totalW + "px"
    fields.forEach((f, c) => {
      const cell = document.createElement("div")
      cell.className = "hg-cell" + (c === 0 ? " first" : "") + (isNum(f) ? " num" : "")
      cell.style.width = widths[c] + "px"
      cell.dataset.c = c
      el.append(cell)
    })
    return el
  }

  function render() {
    const top = scroller.scrollTop
    const first = Math.max(0, Math.floor(top / ROW_H) - BUFFER)
    const last = Math.min(state.total - 1, Math.ceil((top + scroller.clientHeight) / ROW_H) + BUFFER)
    const spare = []
    for (const [i, el] of rendered) if (i < first || i > last) { rendered.delete(i); spare.push(el) }
    for (let i = first; i <= last; i++) {
      if (rendered.has(i)) continue
      const el = spare.pop() || makeRow(i)
      el.dataset.r = i
      el.style.transform = `translateY(${i * ROW_H}px)`
      fill(el, i)
      if (!el.parentNode) body.append(el)
      rendered.set(i, el)
    }
    spare.forEach(el => el.remove())
  }

  let queued = false
  scroller.addEventListener("scroll", () => {
    if (queued) return
    queued = true
    requestAnimationFrame(() => { queued = false; render() })
  })

  function reset() {
    state.gen++
    blocks = new Map(); byId = new Map()
    rendered.forEach(el => el.remove()); rendered = new Map()
    scroller.scrollTop = 0
    load(0).then(render)
    blocks.set(0, null)
  }

  function setActive(r, c) {
    const old = rendered.get(state.active.r)
    state.active = { r: Math.max(0, Math.min(state.total - 1, r)), c: Math.max(0, Math.min(fields.length - 1, c)) }
    if (old) fill(old, +old.dataset.r)
    const y = state.active.r * ROW_H
    if (y < scroller.scrollTop) scroller.scrollTop = y
    if (y + ROW_H * 2 > scroller.scrollTop + scroller.clientHeight) scroller.scrollTop = y + ROW_H * 2 - scroller.clientHeight
    render()
    const el = rendered.get(state.active.r)
    if (el) { fill(el, state.active.r); el.children[state.active.c].scrollIntoView({ block: "nearest", inline: "nearest" }) }
  }

  function edit(initial) {
    const { r, c } = state.active, row = rowAt(r), f = fields[c]
    if (!row || editor) return
    const cell = rendered.get(r).children[c]
    editor = document.createElement("input")
    editor.className = "hg-edit"
    editor.value = initial ?? format({ type: "text" }, row.vals[f.id])
    editor.style.cssText = `left:${cell.offsetLeft}px;top:${r * ROW_H}px;width:${widths[c]}px;height:${ROW_H}px`
    body.append(editor)
    editor.focus()
    const done = save => {
      if (!editor) return
      const text = editor.value
      editor.remove(); editor = null
      scroller.focus()
      if (!save) return
      const value = isNum(f) ? Number(text) : f.type === "checkbox" ? text === "true" : Array.isArray(row.vals[f.id]) ? text.split(/,\s*/) : text
      row.vals[f.id] = value
      fill(rendered.get(r), r)
      const t = performance.now()
      fetch("/cell", { method: "POST", body: JSON.stringify({ id: row.id, field: f.id, value }) })
        .then(() => setStat(`saved ${f.name} in ${Math.round(performance.now() - t)} ms`))
    }
    editor.onkeydown = e => {
      e.stopPropagation()
      if (e.key === "Enter") { done(true); setActive(r + 1, c) }
      if (e.key === "Tab") { e.preventDefault(); done(true); setActive(r, c + 1) }
      if (e.key === "Escape") done(false)
    }
    editor.onblur = () => done(true)
  }

  body.addEventListener("click", e => {
    const cell = e.target.closest(".hg-cell")
    if (cell) setActive(+cell.parentNode.dataset.r, +cell.dataset.c)
  })
  body.addEventListener("dblclick", () => edit())
  scroller.addEventListener("keydown", e => {
    const { r, c } = state.active, page = Math.floor(scroller.clientHeight / ROW_H) - 2
    const moves = { ArrowDown: [1, 0], ArrowUp: [-1, 0], ArrowRight: [0, 1], ArrowLeft: [0, -1], PageDown: [page, 0], PageUp: [-page, 0], Tab: [0, e.shiftKey ? -1 : 1] }
    if (moves[e.key]) { e.preventDefault(); setActive(r + moves[e.key][0], c + moves[e.key][1]) }
    else if (e.key === "Enter" || e.key === "F2") { e.preventDefault(); edit() }
    else if (e.key.length === 1 && !e.ctrlKey && !e.metaKey) { e.preventDefault(); edit(e.key) }
  })

  await load(0)
  render()
  scroller.focus()

  return {
    filter(text) { state.q = text; reset() },
    remoteEdit({ id, field, value, by }) {
      const i = byId.get(id)
      if (i === undefined) return
      const row = rowAt(i)
      if (!row) return
      row.vals[field] = value
      const el = rendered.get(i)
      if (!el) return
      fill(el, i)
      if (by !== "you") {
        const cell = el.children[fields.findIndex(f => f.id === field)]
        cell.classList.remove("flash"); void cell.offsetWidth; cell.classList.add("flash")
      }
    },
    scroller,
    rowsInDom: () => rendered.size
  }
}
