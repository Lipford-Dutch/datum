import { send } from "grid/api"

// One entry per gesture, keyed by stable row id and field key, so it does
// not depend on what is on screen: a reload of the rows (Find, a filter,
// sort or grouping, Refresh) keeps it. The server returns only actual
// edits, with both values in their stored form, and the ids of rows a
// paste added ({ cells, added }). Leaving the table or the view ends it.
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

  // body: what to send, or a function that says so once it is this write's turn.
  write(method, url, body) {
    return this.enqueue(async () => {
      const answer = await send(method, url, typeof body === "function" ? await body() : body)
      const { added = [], ...cells } = answer.data.undo || {}
      // A bulk task (202, over 500 rows) is a change of its own that is not
      // undone here: it leaves a mark, so the next Ctrl+Z says so once
      // instead of undoing what came before it, which stays for the press
      // after. An entry the task overtook fails on its own when replayed.
      if (answer.status === 202) {
        this.redo.length = 0
        this.undo.push({ background: true })
      } else if (answer.ok && (added.length || Object.keys(cells).length)) {
        this.redo.length = 0
        this.undo.push({ cells, added })
      }
      if (this.undo.length > 50) this.undo.shift()
      return answer
    })
  }

  replay(redo) {
    return this.enqueue(async () => {
      const grid = this.grid
      if (grid.history !== this || !grid.editable || grid.editor) return
      const from = redo ? this.redo : this.undo
      const to = redo ? this.undo : this.redo
      const entry = from.at(-1)
      if (!entry) return grid.say(redo ? "Nothing to redo." : "Nothing to undo.")
      if (entry.background) {
        from.pop()
        return grid.say("That change was too large to undo here.")
      }

      const answer = await send("PATCH", `/pages/${grid.tableId}/cells`, { rows: replayed(entry, redo) })
      if (grid.history !== this) return
      if (!answer.ok) {
        // Refused for good (the cell changed since, or its row or field is
        // gone): drop it, so the next press reaches the change before it.
        if (REFUSED.includes(answer.status)) {
          from.pop()
          grid.say(answer.status === 409 ? `That change can't be ${redo ? "redone" : "undone"}: someone has edited the cell since.`
            : `That change can't be ${redo ? "redone" : "undone"}. ${answer.errors.join(" ")}`)
        } else {
          grid.say(`${redo ? "Redo" : "Undo"} failed. ${answer.errors.join(" ")}`)
        }
        return grid.refreshVisible()
      }
      to.push(from.pop())
      grid.refused.clear()
      answer.data.rows.forEach(row => grid.source.replace(row))
      grid.keepUnsaved()
      grid.repaint()
      if (entry.added.length) await grid.refreshVisible()
      else grid.soonSummaries()
      grid.say(redo ? "Change redone." : "Change undone.")
    })
  }
}

// Answers that mean the entry can never be replayed.
const REFUSED = [ 404, 409, 422 ]

// The rows to send: each changed cell back (or forward) with the value
// expected there now, and the rows a paste added to the trash on undo, out
// of it on redo.
function replayed({ cells, added }, redo) {
  const rows = Object.entries(cells).map(([ id, fields ]) => {
    const values = {}, expected = {}
    for (const [ key, pair ] of Object.entries(fields)) {
      values[key] = pair[redo ? 1 : 0]
      expected[key] = pair[redo ? 0 : 1]
    }
    return { id: Number(id), values, expected }
  })
  return rows.concat(added.map(id => ({ id, values: {}, expected: {}, [redo ? "restore" : "trash"]: true })))
}
