import { ActionTextAttachmentNode, CustomActionTextAttachmentNode, Extension, Lexical, configure } from "lexxy"
import { toast } from "toast"

// datum keeps only files uploaded to it (Page::Body::Attachments), and an
// editor never loads one from another site. What a paste or a drop brings
// that would is left out before it is drawn, so the text around it saves, and
// the member is told how to add it. A pasted picture that brings its own file
// is uploaded, and has a signed id, as every kept file has.
//
// What the text held when it was opened is known by its signed id and stays,
// also when it is cut and pasted (its address may name a host datum had
// before). One stored without a signed id goes, and nothing is said: nobody
// pasted it.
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

const loadsOutside = node => node instanceof CustomActionTextAttachmentNode
  ? drawsOutside(node.innerHtml)
  : [ node.src, node.previewSrc, node.previewStatusUrl ].some(outside)

class OutsideFiles extends Extension {
  get lexicalExtension() {
    const known = new Set()
    const check = node => {
      const brought = ($hasUpdateTag(PASTE_TAG) || dropping) && !$getNodeByKey(node.getKey(), $getEditor().getEditorState())
      if (node.uploadError) return
      if (node.sgid && (!brought || known.has(node.sgid) || !loadsOutside(node))) return known.add(node.sgid)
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
