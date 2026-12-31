// Configure your import map in config/importmap.rb. Read more: https://github.com/rails/importmap-rails
import "history_guard" // first: its back-gesture listener must run before Turbo's (M14)
import "signed_in" // before presses: a hidden page's notice handles its own keys and clicks
import "presses" // before anything else listens for a press
import { Turbo } from "@hotwired/turbo-rails"
import "controllers"
import { confirmForTurbo } from "confirm"

import "lexxy"
import { tooLarge } from "uploads"
import { toast } from "toast"
import "outside_files"
import "cursor"
import "block_formats"
import "comment_edits"
import "leaving" // here and not only with the forms' controllers, which may come late
import "signed_out"

// Questions (data-turbo-confirm) are asked in datum's own dialog.
Turbo.config.forms.confirm = confirmForTurbo

// A file too large for the workspace never starts uploading from an editor.
document.addEventListener("lexxy:file-accept", event => {
  const problem = tooLarge([ event.detail.file ])
  if (!problem) return
  event.preventDefault()
  toast(problem)
})

// A stream message puts the focus back when what had it was replaced. The
// renderer in turbo-rails 2.0.23 does so a frame later even if the member has
// moved on by then (#216); here, as in Turbo's own later fix (hotwired/turbo
// 0c2bcb85cc), only when nothing else has the focus. Leaves out what no stream
// of datum's uses: data-turbo-permanent and autofocus in a message. Goes when
// turbo-rails has that fix: turbo_stream_focus_test.rb fails then.
Turbo.session.streamMessageRenderer.render = ({ fragment }) => {
  const { id } = document.activeElement || {}
  document.documentElement.append(fragment)
  requestAnimationFrame(() => {
    const lost = !document.activeElement || document.activeElement === document.body
    if (id && lost) document.getElementById(id)?.focus()
  })
}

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
