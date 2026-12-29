import { send } from "grid/api"

// Background tasks this grid started (a large clear: BulkTask), mixed into
// Grid. Their progress arrives on the table's stream; the grid also asks the
// server where a task has got after a quiet spell and on reconnecting, so it
// never waits on an event that will not come. A task that stopped says how
// far it got and offers to do the rest (the same rows as before).
const QUIET = 10_000
const WORDS = {
  clear: {
    doing: ({ done, total }) => (done ? `Clearing… ${done.toLocaleString()} of ${total.toLocaleString()} rows done.` : `Clearing ${total.toLocaleString()} rows…`),
    done: ({ count }) => `Cleared ${count === 1 ? "1 value" : `${count.toLocaleString()} values`}.`,
    rest: "Clear the rest"
  },
  recalculate: {
    doing: ({ done, total }) => `Recalculating… ${done.toLocaleString()} of ${total.toLocaleString()} rows done.`,
    done: ({ total }) => `Recalculated ${total === 1 ? "1 row" : `${total.toLocaleString()} rows`}.`,
    rest: "Recalculate the rest"
  },
  bulk_edit: {
    doing: ({ done, total }) => (done ? `Updating… ${done.toLocaleString()} of ${total.toLocaleString()} rows done.` : `Updating ${total.toLocaleString()} rows…`),
    done: ({ count }) => `Updated ${count === 1 ? "1 row" : `${count.toLocaleString()} rows`}.`,
    rest: "Update the rest"
  },
  bulk_trash: {
    doing: ({ done, total }) => (done ? `Moving to trash… ${done.toLocaleString()} of ${total.toLocaleString()} rows done.` : `Moving ${total.toLocaleString()} rows to trash…`),
    done: ({ count }) => `${count === 1 ? "1 row is" : `${count.toLocaleString()} rows are`} in the trash.`,
    rest: "Move the rest to trash"
  }
}
const FINAL = [ "done", "stopped" ]

export default {
  watchTask(task) {
    this.showTask(task)
    this.checkTask()
  },

  heardTask(task) {
    if (task.id === this.task?.id) this.showTask(task)
    // A recalculation's progress changes the cells it marks as recalculating.
    if (task.state === "done" || (task.kind === "recalculate" && task.done)) this.soon(() => this.refreshVisible())
  },

  // Shows where a task is, ignoring news older than what is shown.
  showTask(task) {
    if (this.closed) return
    const shown = this.task?.id === task.id ? this.task : null
    if (shown && FINAL.includes(shown.state) && !FINAL.includes(task.state) && !this.resuming) return
    if (shown && !FINAL.includes(task.state) && task.done < shown.done) return

    const words = WORDS[task.kind] || WORDS.clear
    clearTimeout(this.taskTimer)
    this.task = task
    if (task.state === "done") {
      this.task = null
      this.say(words.done(task))
      this.refreshVisible()
    } else if (task.state === "stopped") {
      this.say(task.message, { label: words.rest, action: () => this.resumeTask() })
    } else {
      this.say(words.doing(task))
      this.taskTimer = setTimeout(() => this.checkTask(), QUIET)
    }
  },

  // Asks the server where the task has got (and so starts again a task its
  // process lost).
  async checkTask() {
    const task = this.task
    if (!task || FINAL.includes(task.state)) return
    const answer = await this.read(`/pages/${this.tableId}/tasks/${task.id}.json`)
    if (this.task?.id !== task.id) return
    if (answer.ok) this.showTask(answer.data.task)
    else this.taskTimer = setTimeout(() => this.checkTask(), QUIET)
  },

  async resumeTask() {
    const task = this.task
    if (!task) return
    this.resuming = true
    const answer = await send("POST", `/pages/${this.tableId}/tasks/${task.id}/resumption`)
    if (answer.ok) this.showTask(answer.data.task)
    else this.say(answer.errors.join(" "))
    this.resuming = false
  }
}
