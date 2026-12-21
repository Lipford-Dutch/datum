import { openPanel, closePopup, element } from "grid/menu"
import { send } from "grid/api"
import { confirm } from "confirm"
import { toast } from "toast"

// Bulk actions on a multi-row selection, mixed into Grid: a calm action bar
// shown to editors when 2+ rows are selected, with "Edit field…" (one
// editable field set or cleared across all selected rows) and "Move to trash"
// (with confirmation and 1-click Undo). Never shown to viewers. Both name
// the selected rows as selection() sends them (#94); Apply waits for a value
// or "Clear value", so nothing is blanked by accident.
const BULK_UNSUPPORTED = new Set([ "attachment", "link" ])
// No value chosen: an empty input, "Choose…", or no choices ticked.
const blank = value => value === null || value === undefined || (typeof value === "string" && value.trim() === "") ||
  (Array.isArray(value) && value.length === 0)

export default {
  bulkEditableFields() {
    return this.fields.filter(field => !field.system && !BULK_UNSUPPORTED.has(field.type))
  },

  updateBulkBar() {
    const bar = this.el.bulk
    if (!bar) return
    if (!this.editable || !this.display || this.active.r < 0) {
      bar.hidden = true
      bar.dataset.count = "0"
      return
    }
    const places = this.selectedRows()
    if (places.length < 2) {
      bar.hidden = true
      bar.dataset.count = "0"
      return
    }
    bar.hidden = false
    const countText = String(places.length)
    if (bar.dataset.count === countText && bar.childElementCount > 0) return
    bar.dataset.count = countText
    const count = element("span", { className: "label grid-bulk__count", text: `${places.length.toLocaleString()} rows selected` })
    const edit = element("button", {
      type: "button", className: "button grid-bulk__edit", "aria-haspopup": "dialog", text: "Edit field…",
      onclick: event => this.openBulkEdit(event.currentTarget)
    })
    const trash = element("button", {
      type: "button", className: "button button--quiet grid-bulk__trash", text: "Move to trash",
      onclick: () => this.bulkTrashRows()
    })
    const clear = element("button", {
      type: "button", className: "button button--quiet grid-bulk__clear", text: "Clear",
      "aria-label": "Clear selection",
      onclick: () => this.moveTo(this.active.r, this.active.c)
    })
    bar.replaceChildren(count, edit, trash, clear)
  },

  openBulkEdit(anchor) {
    if (!this.editable) return
    const places = this.selectedRows()
    if (places.length === 0) return
    const editableFields = this.bulkEditableFields()
    if (editableFields.length === 0) return this.say("No editable fields in this table.")

    const activeField = this.activeField()
    const initial = editableFields.find(f => f.key === activeField?.key) || editableFields.find(f => !f.primary) || editableFields[0]
    const label = places.length === 1 ? "1 row" : `${places.length.toLocaleString()} rows`

    openPanel({
      anchor: anchor || this.el.bulk || this.viewport,
      title: `Edit ${label}`,
      returnTo: anchor || this.activeCell() || this.viewport,
      build: body => {
        const form = element("form", { className: "grid-bulk-form" })
        const fieldSelect = element("select", { className: "input", "aria-label": "Field" })
        editableFields.forEach(f => fieldSelect.append(element("option", { value: f.key, text: f.name })))
        fieldSelect.value = initial.key

        const valueSlot = element("div", { className: "grid-bulk-form__value" })
        const clearBox = element("input", { type: "checkbox", id: "grid-bulk-clear" })
        const clearRow = element("div", { className: "field--check" }, clearBox, element("label", { for: "grid-bulk-clear", text: "Clear value" }))
        const status = element("p", { className: "hint", role: "status" })

        let readValue = () => ""
        let disableValue = () => {}
        let submit = null

        // Apply waits until there is a value to set, or Clear value is ticked.
        const ready = () => {
          if (!submit || submit.dataset.busy) return
          const empty = !clearBox.checked && blank(readValue())
          submit.disabled = empty
          status.textContent = empty ? "Choose a value, or tick Clear value." : ""
        }

        const renderValueControl = () => {
          const field = editableFields.find(f => f.key === fieldSelect.value) || editableFields[0]
          const built = this.bulkValueControl(field)
          readValue = built.read
          disableValue = built.disable
          valueSlot.replaceChildren(
            element("label", { className: "label", text: "Value", for: built.id }),
            built.node
          )
          clearBox.checked = false
          disableValue(false)
          ready()
        }

        fieldSelect.addEventListener("change", renderValueControl)
        clearBox.addEventListener("change", () => disableValue(clearBox.checked))
        form.addEventListener("input", ready)
        form.addEventListener("change", ready)

        submit = element("button", { type: "submit", className: "button button--primary", text: `Apply to ${label}` })
        const cancel = element("button", { type: "button", className: "button button--quiet", text: "Cancel", onclick: () => closePopup() })
        const actions = element("div", { className: "popup__row" }, submit, cancel)

        form.addEventListener("submit", async event => {
          event.preventDefault()
          const clear = clearBox.checked
          const value = clear ? null : readValue()
          if (!clear && blank(value)) return ready()
          submit.disabled = true
          submit.dataset.busy = "true"
          status.textContent = "Applying…"
          const selection = await this.selection(places)
          const answer = selection
            ? await this.history.write("POST", `/pages/${this.tableId}/bulk_action`, { operation: "edit", ...selection, field: fieldSelect.value, value, clear })
            : { ok: false, errors: [ "Some rows could not be loaded. Try again." ] }
          delete submit.dataset.busy
          submit.disabled = false
          if (!answer.ok) {
            status.textContent = answer.errors.join(" ")
            return
          }
          closePopup()
          if (answer.status === 202) return this.watchTask(answer.data.task)
          const updated = answer.data.updated
          this.say(updated === 0 ? "No rows needed changing." : `Updated ${updated === 1 ? "1 row" : `${updated.toLocaleString()} rows`}.`)
          this.refreshVisible()
        })

        form.append(
          element("div", { className: "grid-bulk-form__field" }, element("label", { className: "label", text: "Field", for: "grid-bulk-field" }), fieldSelect),
          valueSlot,
          clearRow,
          actions,
          status
        )
        fieldSelect.id = "grid-bulk-field"
        renderValueControl()
        body.append(form)
      }
    })
  },

  bulkValueControl(field) {
    const id = "grid-bulk-value"
    if (field.type === "checkbox") {
      const node = element("select", { id, className: "input", "aria-label": "Value" })
      node.append(element("option", { value: "true", text: "Checked" }), element("option", { value: "false", text: "Unchecked" }))
      return { id, node, read: () => node.value === "true", disable: off => { node.disabled = off } }
    }
    if (field.type === "single_select") {
      const node = element("select", { id, className: "input", "aria-label": "Value" })
      node.append(element("option", { value: "", text: "Choose…" }))
      ;(field.options?.choices || []).forEach(c => node.append(element("option", { value: c.id, text: c.name })))
      return { id, node, read: () => node.value || null, disable: off => { node.disabled = off } }
    }
    if (field.type === "multi_select") {
      const list = element("ul", { id, className: "popup__list grid-bulk-form__checks" })
      const boxes = (field.options?.choices || []).map(c => {
        const box = element("input", { type: "checkbox", value: c.id, id: `grid-bulk-choice-${c.id}` })
        list.append(element("li", { className: "field--check" }, box, element("label", { for: box.id, text: c.name })))
        return box
      })
      return {
        id,
        node: list,
        read: () => boxes.filter(b => b.checked).map(b => b.value),
        disable: off => boxes.forEach(b => { b.disabled = off })
      }
    }
    if (field.type === "person") {
      const node = element("select", { id, className: "input", "aria-label": "Value" })
      node.append(element("option", { value: "", text: "Choose…" }))
      this.members.forEach(m => node.append(element("option", { value: String(m.id), text: m.name })))
      return { id, node, read: () => (node.value ? Number(node.value) : null), disable: off => { node.disabled = off } }
    }
    if (field.type === "date") {
      const type = field.options?.include_time ? "datetime-local" : "date"
      const node = element("input", { id, type, className: "input", "aria-label": "Value" })
      return { id, node, read: () => node.value, disable: off => { node.disabled = off } }
    }
    if (field.type === "long_text") {
      const node = element("textarea", { id, rows: 2, className: "input", "aria-label": "Value" })
      return { id, node, read: () => node.value, disable: off => { node.disabled = off } }
    }
    const attrs = { id, type: "text", className: "input", "aria-label": "Value" }
    if ([ "number", "currency", "percent" ].includes(field.type)) attrs.inputmode = "decimal"
    const node = element("input", attrs)
    return { id, node, read: () => node.value, disable: off => { node.disabled = off } }
  },

  async bulkTrashRows() {
    if (!this.editable) return
    const places = this.selectedRows()
    if (places.length === 0) return
    const label = places.length === 1 ? "1 row" : `${places.length.toLocaleString()} rows`
    if (!await confirm(`Move ${label} to the trash?`, { action: "Move to trash" })) return

    this.say("Moving to trash…")
    const selection = await this.selection(places)
    if (!selection) return this.say("Some rows could not be loaded. Try again.")
    const answer = await send("POST", `/pages/${this.tableId}/bulk_action`, { operation: "trash", ...selection })
    if (answer.status === 409) return this.say(answer.errors.join(" "))
    if (!answer.ok) return this.say(`Not moved to trash: ${answer.errors.join(" ")}`)
    if (answer.status === 202) return this.watchTask(answer.data.task)

    const ids = answer.data.ids || []
    const count = answer.data.trashed
    const message = count === 1 ? "1 row is in the trash." : `${count.toLocaleString()} rows are in the trash.`
    this.say(message)
    if (ids.length > 0) toast(message, { label: "Undo", action: () => this.bulkRestoreRows(ids) })
    if (this.el.panel && !this.el.panel.hidden && ids.includes(this.openRowId)) this.closeRow()
    this.source.total = Math.max(0, this.source.total - count)
    this.updateDisplay()
    await this.refreshVisible()
    this.moveTo(this.active.r, this.active.c)
  },

  async bulkRestoreRows(ids) {
    const answer = await send("POST", `/pages/${this.tableId}/bulk_action`, { operation: "restore", row_ids: ids })
    if (!answer.ok) return toast(`Could not restore rows: ${answer.errors.join(" ")}`)
    const count = answer.data.restored
    const message = count === 1 ? "1 row is restored." : `${count.toLocaleString()} rows are restored.`
    if (!this.viewport?.isConnected) return toast(message)
    this.source.total += count
    this.updateDisplay()
    await this.refreshVisible()
    this.say(message)
  }
}
