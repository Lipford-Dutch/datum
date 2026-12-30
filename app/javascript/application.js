// Configure your import map in config/importmap.rb. Read more: https://github.com/rails/importmap-rails
import "history_guard" // first: its back-gesture listener must run before Turbo's (M14)
import { Turbo } from "@hotwired/turbo-rails"
import "controllers"
import { confirmForTurbo } from "confirm"

import "lexxy"
import { tooLarge } from "uploads"
import { toast } from "toast"
import "outside_files"
import "cursor"
import "leaving" // here and not only with the forms' controllers, which may come late

// Questions (data-turbo-confirm) are asked in datum's own dialog.
Turbo.config.forms.confirm = confirmForTurbo

// A file too large for the workspace never starts uploading from an editor.
document.addEventListener("lexxy:file-accept", event => {
  const problem = tooLarge([ event.detail.file ])
  if (!problem) return
  event.preventDefault()
  toast(problem)
})

// A sidebar branch changed. Each open copy reloads itself from the server,
// which decides through the access check what this member may see. A branch
// never opened here has no src yet and stays as it is.
Turbo.StreamActions.reload_branch = function () {
  this.targetElements.forEach(frame => {
    if (frame.getAttribute("src")) frame.reload()
  })
}

// A frame's content changed on the server (an activity list, the bell). Each
// copy reloads itself through the normal endpoint, which asks Access for this
// member. One first rendered inline loads from its data-src.
Turbo.StreamActions.reload_frame = function () {
  this.targetElements.forEach(frame => {
    if (frame.getAttribute("src")) frame.reload()
    else if (frame.dataset.src) frame.src = frame.dataset.src
  })
}

// M14: the service worker that makes datum installable and shows the offline
// page. It stores nothing of a member's (app/views/pwa/service_worker.js.erb).
if ("serviceWorker" in navigator) {
  navigator.serviceWorker.register("/service-worker.js", { scope: "/" }).catch(() => {})
}
