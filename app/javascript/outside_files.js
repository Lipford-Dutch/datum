import { ActionTextAttachmentNode, CustomActionTextAttachmentNode, Extension, Lexical, configure } from "lexxy"
import { toast } from "toast"

// datum keeps only files uploaded to it (Page::Body::Attachments), and an
// editor never loads one from another site. What a paste or a drop brings
// that would is left out before it is drawn, so the text around it saves, and
// the member is told how to add it. A pasted picture that brings its own file
// is uploaded, and has a signed id, as every kept file has.
//
// One of datum's own files is known by its signed id, whatever address it was
// copied from (datum may have had another one then): it is kept, and shown
// from here. Whether this member may save it here only the server knows: another
// datum's file has a signed id too, and one of ours may be deleted, or on a page
// they cannot see. So it is asked, and a file it would refuse is left out as
// well. A picture stored without a signed id goes, and nothing is said:
// nobody pasted it.
const { $getEditor, $getNodeByKey, $hasUpdateTag, PASTE_TAG } = Lexical
const LEFT_OUT = "A picture or video from another site was left out. To add it, save it to your device, then upload it here."

// Something dropped from outside the editor (Lexxy's own drags move what is there).
let dropping = false
document.addEventListener("drop", event => {
  dropping = ![ ...event.dataTransfer?.types || [] ].some(type => type.startsWith("application/x-lexxy-"))
  setTimeout(() => { dropping = false })
}, true)

function outside(address) {
  if (!address) return false
  try {
    const { origin, protocol } = new URL(address, location.href)
    return ![ "data:", "blob:" ].includes(protocol) && origin !== location.origin
  } catch {
    return true
  }
}

// Whether drawing this HTML could ask another site for something. A mention's
// and a view's card are only words.
function drawsOutside(html) {
  const { body } = new DOMParser().parseFromString(String(html ?? ""), "text/html") // never loads anything
  if (body.querySelector("[style], [srcset], [background], style, link, svg, iframe, object, embed")) return true
  return [ ...body.querySelectorAll("[src], [poster]") ].some(each => outside(each.getAttribute("src")) || outside(each.getAttribute("poster")))
}

// Whether a signed id names a file stored in a datum. Only read here, not
// checked: the server does that (leaveOutIfRefused).
function namesFile(sgid) {
  try {
    const { _rails } = JSON.parse(atob(sgid.split("--")[0].replaceAll("-", "+").replaceAll("_", "/")))
    return _rails.data.startsWith("gid://datum/ActiveStorage::Blob/")
  } catch {
    return false
  }
}

const loadsOutside = node => node instanceof CustomActionTextAttachmentNode
  ? drawsOutside(node.innerHtml)
  : [ node.src, node.previewSrc, node.previewStatusUrl ].some(outside)

function showFromHere(node) {
  const file = node.getWritable()
  file.src = `/attached_file?${new URLSearchParams({ sgid: node.sgid, ...(node.previewable && { preview: 1 }) })}`
  file.previewSrc = file.previewStatusUrl = null
}

const leftOut = () => toast(LEFT_OUT)

// Takes the file out again when the server says it could not be saved here.
// No answer, or signed out, says nothing about the file: it stays. Undo does
// not bring it back (history-merge).
async function leaveOutIfRefused(editor, key, sgid) {
  const answer = await fetch(`/attached_file.json?${new URLSearchParams({ sgid })}`, { credentials: "same-origin" }).catch(() => null)
  if (answer?.status !== 404) return
  editor.update(() => {
    const node = $getNodeByKey(key)
    if (!node) return
    node.remove()
    queueMicrotask(leftOut)
  }, { tag: "history-merge" })
}

class OutsideFiles extends Extension {
  get lexicalExtension() {
    const asked = new Set() // keys of the files asked about
    const check = node => {
      const brought = ($hasUpdateTag(PASTE_TAG) || dropping) && !$getNodeByKey(node.getKey(), $getEditor().getEditorState())
      if (node.uploadError || (node.sgid && !brought)) return
      const file = node instanceof ActionTextAttachmentNode && node.sgid && namesFile(node.sgid)
      if (file && !asked.has(node.getKey())) {
        asked.add(node.getKey())
        leaveOutIfRefused($getEditor(), node.getKey(), node.sgid)
      }
      if (node.sgid && !loadsOutside(node)) return
      if (file) return showFromHere(node)
      node.remove()
      if (brought) queueMicrotask(leftOut)
    }
    return this.defineExtension({
      name: "datum/outside-files",
      register(editor) {
        const stop = [ ActionTextAttachmentNode, CustomActionTextAttachmentNode ].map(kind => editor.registerNodeTransform(kind, check))
        return () => stop.forEach(each => each())
      }
    })
  }
}

configure({ global: { extensions: [ OutsideFiles ] } })
