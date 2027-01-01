# Pin npm packages by running ./bin/importmap

pin "application"
pin "@hotwired/turbo-rails", to: "turbo.min.js"
pin "@hotwired/stimulus", to: "stimulus.min.js"
pin "@hotwired/stimulus-loading", to: "stimulus-loading.js"
pin_all_from "app/javascript/controllers", under: "controllers"
# The grid (M5): grid_controller.js and the modules it imports.
pin_all_from "app/javascript/grid", under: "grid"

# The page editor, served from the lexxy gem; it loads Active Storage's
# direct upload code (from the activestorage gem) when a file is attached.
pin "lexxy", to: "lexxy.min.js"
pin "@rails/activestorage", to: "activestorage.esm.js"
# Board and calendar views (M7): board_controller.js, calendar_controller.js and their modules.
pin_all_from "app/javascript/layouts", under: "layouts"
# M14: the phone layout's breakpoint (shared by the grid, the layouts and the
# sidebar), and the back gesture taken before Turbo sees it (the sidebar).
pin "phone"
pin "history_guard"
pin "clock" # times on the workspace's clock
pin "confirm" # questions in a <dialog>
pin "presses" # the second press of a double click acts only on what the first one did
pin "double_press"
pin "sends"
pin "toast" # what was just done, with a way to undo it
pin "uploads" # the largest file taken, checked before it is sent
pin "web_address" # what a value opens: a page, an email or a call
pin "typed_early" # what was typed before the scripts were ready
pin "signed_in" # a signed-in page stays hidden or warns once its member is signed out
pin "signed_out" # the signed-out forms are empty when come back to
pin "comment_forms" # a comment being written or edited, until it is sent
pin "leaving" # nothing unsaved is left without asking
pin "outside_files" # pictures pasted from other sites, left out of an editor
pin "cursor" # an editor knows where the cursor is before the next key
pin "block_formats" # choosing a heading, list or quote leaves the cursor where it was
pin "row_forms" # leaving a row open in a side panel, its changes saved first
pin "comment_edits" # a comment being edited stays when the activity list is loaded again
pin "carry" # a side panel's unsaved row text, carried to the row's page when the layout changes
