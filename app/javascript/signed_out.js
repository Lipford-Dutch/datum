// Sign-in, first setup, joining and a new password: who comes back to one of
// these forms finds it empty. The browser may have kept the page in memory, or
// load it anew and put back what was typed. (Sending the page no-store does
// not do: browsers keep such a page in memory too.)
//
// Not on a first visit or a reload: a password manager may have filled the
// form there. Hidden fields stay: a link's token is in one.
import { acted } from "typed_early"

const FIELDS = ".signed-out form input:not([type=hidden]):not([type=submit])"

function empty() {
  document.querySelectorAll(FIELDS).forEach(field => { field.value = "" })
}

// Loaded anew: browsers put values back at different moments of a load. Once
// somebody has done something on the page, what is in it is theirs.
function emptyPutBack() {
  if (performance.getEntriesByType("navigation")[0]?.type === "back_forward" && !acted()) empty()
}

emptyPutBack()
document.addEventListener("DOMContentLoaded", emptyPutBack)
window.addEventListener("load", emptyPutBack)
window.addEventListener("pageshow", event => event.persisted ? empty() : emptyPutBack())
