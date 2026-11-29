import { get } from "grid/api"

// The rows of one view, fetched as JSON in blocks of BLOCK and cached by
// block. A block that is loading is null, so its rows show as placeholders.
// Each reset starts a new generation; an answer from an older one is dropped.
export const BLOCK = 200

export class RowSource {
  constructor(url, { onLoad, onError }) {
    this.url = url
    this.onLoad = onLoad
    this.onError = onError
    this.total = 0
    this.groups = null
    this.gen = 0
    this.clear()
  }

  clear() {
    this.gen++
    this.blocks = new Map()
    this.index = new Map()
  }

  blockUrl(block) {
    return `${this.url}${this.url.includes("?") ? "&" : "?"}offset=${block * BLOCK}&limit=${BLOCK}`
  }

  // The row at index i in the view's order, or null while its block loads.
  row(i) {
    const block = Math.floor(i / BLOCK)
    if (!this.blocks.has(block)) this.load(block)
    const rows = this.blocks.get(block)
    return rows ? rows[i - block * BLOCK] || null : null
  }

  loaded(i) {
    return Boolean(this.blocks.get(Math.floor(i / BLOCK)))
  }

  async load(block) {
    this.blocks.set(block, null)
    const gen = this.gen
    const answer = await get(this.blockUrl(block))
    if (gen !== this.gen) return
    if (!answer.ok) {
      this.onError(answer.errors, answer.status)
      return
    }
    this.store(block, answer.data)
    this.onLoad(block)
  }

  store(block, data) {
    this.total = data.total
    this.groups = data.groups || null
    this.fields = data.fields
    this.blocks.set(block, data.rows)
    data.rows.forEach((row, k) => this.index.set(row.id, block * BLOCK + k))
  }

  // Loads every block from row index first to last, and waits for them.
  async ensure(first, last) {
    const wanted = []
    for (let b = Math.floor(first / BLOCK); b <= Math.floor(Math.max(first, last) / BLOCK); b++) {
      if (!this.blocks.get(b)) wanted.push(b)
    }
    await Promise.all(wanted.map(b => this.load(b)))
  }

  // Reads the blocks again (those holding rows first to last) and swaps
  // them in at once, so what is shown never flashes empty. False when a
  // later reset overtook it.
  async refresh(first, last) {
    const gen = ++this.gen
    const numbers = []
    for (let b = Math.floor(first / BLOCK); b <= Math.floor(Math.max(first, last) / BLOCK); b++) numbers.push(b)
    const answers = await Promise.all(numbers.map(b => get(this.blockUrl(b))))
    if (gen !== this.gen) return false
    const failed = answers.find(answer => !answer.ok)
    if (failed) {
      this.onError(failed.errors, failed.status)
      return false
    }
    this.blocks = new Map()
    this.index = new Map()
    answers.forEach((answer, k) => this.store(numbers[k], answer.data))
    return true
  }

  indexOf(id) {
    return this.index.get(id)
  }

  find(id) {
    const i = this.index.get(id)
    return i === undefined ? null : this.row(i)
  }

  // A row as the server sent it back, in place of the cached one.
  replace(row) {
    const i = this.index.get(row.id)
    if (i === undefined) return
    const rows = this.blocks.get(Math.floor(i / BLOCK))
    if (rows) rows[i % BLOCK] = row
  }
}
