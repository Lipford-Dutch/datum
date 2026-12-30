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
// from here. A picture stored without a signed id goes, and nothing is said:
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

// Whether a signed id names a file stored in datum. Only read here, not
// checked: the server does that when it is asked for the file, and on saving.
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

class OutsideFiles extends Extension {
  get lexicalExtension() {
    const check = node => {
      const brought = ($hasUpdateTag(PASTE_TAG) || dropping) && !$getNodeByKey(node.getKey(), $getEditor().getEditorState())
      if (node.uploadError || (node.sgid && !(brought && loadsOutside(node)))) return
      if (node instanceof ActionTextAttachmentNode && node.sgid && namesFile(node.sgid)) return showFromHere(node)
      node.remove()
      if (brought) queueMicrotask(() => toast(LEFT_OUT))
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
