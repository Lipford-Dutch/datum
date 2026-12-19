import { send } from "grid/api"

// One entry per gesture, keyed by stable row id and field key. The server
// returns only actual edits, with both values in their stored form.
export class GridHistory {
  constructor(grid) {
    this.grid = grid
    this.undo = []
    this.redo = []
    this.pending = Promise.resolve()
  }

  // A quick undo can arrive before its edit has saved. Keep writes and
  // shortcuts in gesture order, including repeated undo and redo.
  enqueue(action) {
    const result = this.pending.then(action)
    this.pending = result.catch(() => {})
    return result
  }

  write(method, url, body) {
    return this.enqueue(async () => {
      const answer = await send(method, url, body)
      const edits = answer.data.undo
      if (answer.status === 202) {
        this.undo.length = this.redo.length = 0
      } else if (answer.ok && edits && Object.keys(edits).length) {
        this.redo.length = 0
        this.undo.push(edits)
        if (this.undo.length > 50) this.undo.shift()
      }
      return answer
    })
  }

  replay(redo) {
    return this.enqueue(async () => {
      const grid = this.grid
      if (grid.history !== this || !grid.editable || grid.editor) return
      const from = redo ? this.redo : this.undo
      const to = redo ? this.undo : this.redo
      const edits = from.at(-1)
      if (!edits) return grid.say(redo ? "Nothing to redo." : "Nothing to undo.")

      const rows = Object.entries(edits).map(([id, fields]) => {
        const values = {}, expected = {}
        for (const [key, pair] of Object.entries(fields)) {
          values[key] = pair[redo ? 1 : 0]
          expected[key] = pair[redo ? 0 : 1]
        }
        return { id: Number(id), values, expected }
      })
      const answer = await send("PATCH", `/pages/${grid.tableId}/cells`, { rows })
      if (grid.history !== this) return
      if (!answer.ok) {
        grid.say(`${redo ? "Redo" : "Undo"} failed. ${answer.errors.join(" ")}`)
        return grid.refreshVisible()
      }
      to.push(from.pop())
      grid.refused.clear()
      answer.data.rows.forEach(row => grid.source.replace(row))
      grid.repaint()
      grid.say(redo ? "Change redone." : "Change undone.")
    })
  }
}
