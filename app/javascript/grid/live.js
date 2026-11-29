import { cable } from "@hotwired/turbo-rails"

// The table's stream (TableChannel): small signals of what changed, which
// the grid reads through its own JSON endpoints. After a dropped connection
// comes back, the rows on screen are read again.
export async function listen(tableId, grid) {
  let connectedBefore = false
  return cable.subscribeTo({ channel: "TableChannel", table_id: tableId }, {
    connected() {
      grid.element.dataset.live = "connected"
      if (connectedBefore) grid.refreshVisible()
      connectedBefore = true
    },
    disconnected() {
      grid.element.dataset.live = "disconnected"
    },
    received(signal) {
      grid.heard(signal)
    }
  })
}
