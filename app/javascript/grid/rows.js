import { get } from "grid/api"

// The rows of one view, fetched as JSON in blocks of BLOCK and cached by
// block. Each block's state lives in one place, this.blocks (block => entry):
//
//   absent                       the first look at it asks for it
//   { state: "loading", request } a request is on its way (rows: what the
//                                block showed before, kept while it is read
//                                again, so nothing flashes empty)
//   { state: "loaded", rows }
//   { state: "failed", timer }    it is asked for again after a wait that
//                                doubles each time, up to MAXIMUM_WAIT
//
// An answer is taken only while its own request still owns the block. A
// block asked for again belongs to the new request; clear() and refresh()
// drop the blocks they make stale, with their retries. So a late answer finds
// nothing to fill and is dropped, and no block is ever left loading with
// nothing on its way to fill it.
export const BLOCK = 200
const FIRST_WAIT = 1000
const MAXIMUM_WAIT = 30000

export class RowSource {
  constructor(url, { onLoad, onError, onFailed }) {
    this.url = url
    this.onLoad = onLoad
    this.onError = onError
    this.onFailed = onFailed
    this.total = 0
    this.groups = null
    this.summaries = null
    this.requests = 0
    this.blocks = new Map()
    this.index = new Map() // row id => place
  }

  // The view is left: nothing is asked for from now on, and a late answer
  // finds nothing to fill.
  close() {
    this.closed = true
    this.clear()
  }

  // Every block is dropped (the view's rows changed): nothing loaded stays.
  clear() {
    this.blocks.forEach(entry => clearTimeout(entry.timer))
    this.blocks = new Map()
    this.index = new Map()
  }

  blockUrl(block) {
    return `${this.url}${this.url.includes("?") ? "&" : "?"}offset=${block * BLOCK}&limit=${BLOCK}`
  }

  // The row at place i in the view's order, or null while its block is not
  // here (asking for it the first time).
  row(i) {
    const block = Math.floor(i / BLOCK)
    const entry = this.blocks.get(block)
    if (!entry) {
      this.load(block)
      return null
    }
    return entry.rows ? entry.rows[i - block * BLOCK] || null : null
  }

  loaded(i) {
    return Boolean(this.blocks.get(Math.floor(i / BLOCK))?.rows)
  }

  // Asks for a block (again). Answers a promise: true once this request has
  // filled it, false when it failed or was overtaken.
  load(block) {
    if (this.closed) return Promise.resolve(false)
    const before = this.blocks.get(block)
    clearTimeout(before?.timer)
    const request = ++this.requests
    const promise = get(this.blockUrl(block), { left: () => this.closed }).then(answer => this.settle(block, request, answer))
    this.blocks.set(block, { state: "loading", request, promise, rows: before?.rows, tries: before?.tries || 0, heard: [] })
    return promise
  }

  // Notes a change for every block on its way: the answer may have been read
  // before it, so whoever takes the answer (onLoad) makes the change again.
  heard(change) {
    this.blocks.forEach(entry => entry.heard?.push(change))
  }

  settle(block, request, answer) {
    const entry = this.blocks.get(block)
    if (entry?.request !== request) return false
    if (answer.status === 404 || answer.status === 422) {
      this.drop(block)
      this.onError(answer.errors, answer.status)
      return false
    }
    if (!answer.ok) {
      this.retryLater(block, entry)
      return false
    }
    this.store(block, answer.data)
    this.onLoad(block, entry.heard)
    return true
  }

  retryLater(block, entry) {
    const tries = entry.tries + 1
    const wait = Math.min(MAXIMUM_WAIT, FIRST_WAIT * 2 ** (tries - 1))
    const timer = setTimeout(() => {
      if (this.blocks.get(block)?.timer === timer) this.load(block)
    }, wait)
    this.blocks.set(block, { state: "failed", timer, tries, rows: entry.rows })
    this.onFailed(block, wait)
  }

  // Asks for every failed block now.
  retryNow() {
    this.blocks.forEach((entry, block) => entry.state === "failed" && this.load(block))
  }

  get failing() {
    return [ ...this.blocks.values() ].some(entry => entry.state === "failed")
  }

  store(block, data) {
    this.total = data.total
    if (data.summaries) this.summaries = data.summaries
    if (!data.groups) {
      this.groups = null
    } else if (data.summaries || !this.groups) {
      this.groups = data.groups
    }
    this.fields = data.fields
    this.unindex(block)
    this.blocks.set(block, { state: "loaded", rows: data.rows, tries: 0 })
    data.rows.forEach((row, k) => this.index.set(row.id, block * BLOCK + k))
  }

  drop(block) {
    clearTimeout(this.blocks.get(block)?.timer)
    this.unindex(block)
    this.blocks.delete(block)
  }

  unindex(block) {
    this.blocks.get(block)?.rows?.forEach((row, k) => {
      if (this.index.get(row.id) === block * BLOCK + k) this.index.delete(row.id)
    })
  }

  numbers(first, last) {
    const numbers = []
    for (let b = Math.floor(first / BLOCK); b <= Math.floor(Math.max(first, last) / BLOCK); b++) numbers.push(b)
    return numbers
  }

  // Loads every block from place first to last, and waits for them.
  async ensure(first, last) {
    await Promise.all(this.numbers(first, last).map(block => {
      const entry = this.blocks.get(block)
      if (entry?.state === "loaded") return true
      return entry?.state === "loading" ? entry.promise : this.load(block)
    }))
  }

  // Reads the blocks holding places first to last again, showing what they
  // had until the answers come; every other block is dropped, since the
  // rows' order may have changed. True when all of them loaded; a block
  // that failed is tried again on its own.
  async refresh(first, last) {
    const keep = this.numbers(first, last)
    ;[ ...this.blocks.keys() ].forEach(block => keep.includes(block) || this.drop(block))
    const results = await Promise.all(keep.map(block => this.load(block)))
    return results.every(Boolean)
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
    const rows = this.blocks.get(Math.floor(i / BLOCK))?.rows
    if (rows) rows[i % BLOCK] = row
  }
}
