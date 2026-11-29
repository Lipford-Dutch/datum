// Configure your import map in config/importmap.rb. Read more: https://github.com/rails/importmap-rails
import { Turbo } from "@hotwired/turbo-rails"
import "controllers"

import "lexxy"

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
