import { Controller } from "@hotwired/stimulus"
import { toast } from "toast"

// The sidebar page tree, following the ARIA tree pattern: one item is in the
// tab order; Up and Down move, Right expands or goes to the first child, Left
// collapses or goes to the parent, Home and End jump, Enter opens the page.
// Expanded branches are remembered in this browser and load when first
// opened. Editors drag a page onto another to put it inside, or onto the top
// or bottom edge of one to put it before or after.
const STORAGE_KEY = "datum.tree.expanded"

export default class extends Controller {
  static targets = [ "item" ]

  connect() {
    this.markCurrent = this.markCurrent.bind(this)
    document.addEventListener("turbo:load", this.markCurrent)
    this.markCurrent()
  }

  disconnect() {
    document.removeEventListener("turbo:load", this.markCurrent)
  }

  itemTargetConnected(item) {
    if (this.expandedIds.has(item.dataset.pageId)) this.setExpanded(item, true)
    if (this.isCurrent(item)) item.setAttribute("aria-current", "page")
    this.ensureTabStop()
  }

  itemTargetDisconnected() {
    this.ensureTabStop()
  }

  // Keyboard

  keydown(event) {
    const item = event.target.closest('[role="treeitem"]')
    if (!item || event.altKey || event.ctrlKey || event.metaKey) return

    const items = this.visibleItems
    const index = items.indexOf(item)
    switch (event.key) {
      case "ArrowDown": this.focus(items[index + 1]); break
      case "ArrowUp": this.focus(items[index - 1]); break
      case "Home": this.focus(items[0]); break
      case "End": this.focus(items[items.length - 1]); break
      case "ArrowRight":
        if (this.isExpanded(item)) this.focus(this.groupOf(item)?.querySelector('[role="treeitem"]'))
        else this.setExpanded(item, true)
        break
      case "ArrowLeft":
        if (this.isExpanded(item)) this.setExpanded(item, false)
        else this.focus(this.parentOf(item))
        break
      default: return
    }
    event.preventDefault()
  }

  toggleFromPointer(event) {
    const item = event.currentTarget.parentElement.querySelector('[role="treeitem"]')
    this.setExpanded(item, !this.isExpanded(item))
  }

  // Dragging (editors only: their items are draggable)

  dragStart(event) {
    const item = event.target.closest?.('[role="treeitem"]')
    if (!item || item.getAttribute("draggable") !== "true") return

    this.dragged = item
    event.dataTransfer.effectAllowed = "move"
    event.dataTransfer.setData("text/plain", item.href)
  }

  dragOver(event) {
    const row = event.target.closest?.(".tree__row")
    const target = row?.querySelector('[role="treeitem"]')
    if (!this.dragged || !target || this.dragged.closest(".tree__node").contains(target)) return

    event.preventDefault()
    event.dataTransfer.dropEffect = "move"
    const box = row.getBoundingClientRect()
    const offset = (event.clientY - box.top) / box.height
    this.clearDropMarks()
    row.dataset.drop = offset < 0.25 ? "before" : offset > 0.75 ? "after" : "inside"
  }

  dragLeave(event) {
    const row = event.target.closest?.(".tree__row")
    if (row && !row.contains(event.relatedTarget)) delete row.dataset.drop
  }

  async drop(event) {
    const row = event.target.closest?.(".tree__row")
    const place = row?.dataset.drop
    const dragged = this.dragged
    this.dragEnd()
    if (!place || !dragged) return

    event.preventDefault()
    const node = row.closest(".tree__node")
    let parentId, beforeId
    if (place === "inside") {
      parentId = node.dataset.pageId
      beforeId = ""
    } else {
      parentId = node.parentElement.closest("[data-parent-id]").dataset.parentId
      let next = place === "before" ? node : node.nextElementSibling
      if (next && next.dataset.pageId === dragged.dataset.pageId) next = next.nextElementSibling
      beforeId = next?.dataset.pageId || ""
    }
    if (place === "inside") this.setExpanded(node.querySelector('[role="treeitem"]'), true)
    await this.move(dragged, parentId, beforeId)
  }

  dragEnd() {
    this.dragged = null
    this.clearDropMarks()
  }

  // The server re-renders the branches that changed in every sidebar, this one included.
  async move(item, parentId, beforeId) {
    const response = await fetch(item.dataset.moveUrl, {
      method: "PATCH",
      headers: { "Accept": "application/json", "X-CSRF-Token": document.querySelector('meta[name="csrf-token"]')?.content },
      body: new URLSearchParams({ parent_id: parentId, before_id: beforeId })
    })
    if (!response.ok) {
      const { error } = await response.json().catch(() => ({}))
      toast(error || "That page could not be moved.")
    }
  }

  // Helpers

  get visibleItems() {
    return this.itemTargets.filter(item => !item.parentElement.closest("[hidden]"))
  }

  focus(item) {
    if (!item) return
    this.itemTargets.forEach(other => other.tabIndex = -1)
    item.tabIndex = 0
    item.focus()
  }

  ensureTabStop() {
    const items = this.visibleItems
    if (items.some(item => item.tabIndex === 0)) return

    const stop = items.find(item => item.getAttribute("aria-current") === "page") || items[0]
    if (stop) stop.tabIndex = 0
  }

  markCurrent() {
    this.itemTargets.forEach(item => {
      if (this.isCurrent(item)) item.setAttribute("aria-current", "page")
      else item.removeAttribute("aria-current")
    })
    const current = this.itemTargets.find(item => this.isCurrent(item))
    if (current && !current.parentElement.closest("[hidden]")) {
      this.itemTargets.forEach(item => item.tabIndex = -1)
      current.tabIndex = 0
    }
    this.ensureTabStop()
  }

  // The page shown, or one of its own screens (a view of a table, its
  // sharing, its rules): everything under the page's address.
  isCurrent(item) {
    const path = window.location.pathname
    return path === item.pathname || (/^\/pages\/\d+$/.test(item.pathname) && path.startsWith(`${item.pathname}/`))
  }

  isExpanded(item) {
    return item.getAttribute("aria-expanded") === "true"
  }

  // Pages expand; the "Show more pages" item has no group and does not.
  setExpanded(item, expanded) {
    const group = item && this.groupOf(item)
    if (!group) return

    item.setAttribute("aria-expanded", expanded)
    group.hidden = !expanded
    if (expanded && !group.getAttribute("src")) group.src = group.dataset.src

    const ids = this.expandedIds
    expanded ? ids.add(item.dataset.pageId) : ids.delete(item.dataset.pageId)
    this.expandedIds = ids
  }

  groupOf(item) {
    const id = item.getAttribute("aria-owns")
    return id && document.getElementById(id)
  }

  parentOf(item) {
    const group = item.closest('[role="group"]')
    return group && this.element.querySelector(`[aria-owns="${group.id}"]`)
  }

  clearDropMarks() {
    this.element.querySelectorAll("[data-drop]").forEach(row => delete row.dataset.drop)
  }

  get expandedIds() {
    try {
      return new Set(JSON.parse(localStorage.getItem(STORAGE_KEY)) || [])
    } catch {
      return new Set()
    }
  }

  set expandedIds(ids) {
    try {
      localStorage.setItem(STORAGE_KEY, JSON.stringify([ ...ids ]))
    } catch {
      // Private windows may refuse storage; the tree still works, it just forgets.
    }
  }
}
