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
// they cannot see. A mention and an embedded view are the same. So it is asked,
// and what it would refuse is left out as well. A picture stored without a signed id goes, and nothing is said:
// nobody pasted it.
const { $getEditor, $getNodeByKey, $hasUpdateTag, $nodesOfType, PASTE_TAG } = Lexical
const LEFT_OUT = "A picture or video from another site was left out. To add it, save it to your device, then upload it here."
const WORDS = {
  "application/vnd.actiontext.mention": "A mention was left out, because it cannot be used here. To mention someone, type @.",
  "application/vnd.datum.view": "An embedded view was left out, because it cannot be used here."
}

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
// checked: the server does that (Refusals).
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

const wordsFor = node => WORDS[node.contentType] || LEFT_OUT

// What one editor may not keep, by signed id. The server is asked once, as
// something is pasted; what it refuses is taken out then, and again whenever
// Undo or Redo brings it back, which would stop the page from saving.
class Refusals {
  constructor(editor, url) {
    this.editor = editor
    this.url = url
    this.asked = new Set()
    this.refused = new Set()
  }

  // No answer, or signed out, says nothing about it: it stays.
  async ask(node) {
    const { sgid } = node
    if (!this.url || this.asked.has(sgid)) return
    this.asked.add(sgid)
    const words = wordsFor(node)
    const address = new URL(this.url, location.href)
    address.searchParams.set("sgid", sgid)
    const answer = await fetch(address, { headers: { Accept: "application/json" }, credentials: "same-origin" }).then(response => response.ok ? response.json() : null).catch(() => null)
    if (answer?.savable !== false) return this.asked.delete(sgid)
    this.refused.add(sgid)
    this.editor.update(() => {
      const nodes = KINDS.flatMap(kind => $nodesOfType(kind)).filter(each => each.sgid === sgid)
      nodes.forEach(each => each.remove())
      if (nodes.length) queueMicrotask(() => toast(words))
    }, { tag: "history-merge" })
  }

  // Back by Undo or Redo: nothing new to say, it was said when it was left out.
  returned(mutations) {
    if (!this.refused.size || ![ ...mutations.values() ].includes("created")) return
    this.editor.update(() => {
      for (const [ key, mutation ] of mutations) {
        const node = mutation === "created" && $getNodeByKey(key)
        if (node && this.refused.has(node.sgid)) node.remove()
      }
    }, { tag: "history-merge" })
  }
}

const KINDS = [ ActionTextAttachmentNode, CustomActionTextAttachmentNode ]

class OutsideFiles extends Extension {
  get lexicalExtension() {
    const url = this.editorElement.dataset.attachableUrl
    let refusals
    const check = node => {
      const brought = ($hasUpdateTag(PASTE_TAG) || dropping) && !$getNodeByKey(node.getKey(), $getEditor().getEditorState())
      if (node.uploadError || (node.sgid && !brought)) return
      if (node.sgid && refusals.refused.has(node.sgid)) {
        const words = wordsFor(node)
        node.remove()
        return queueMicrotask(() => toast(words))
      }
      if (node.sgid) refusals.ask(node)
      if (node.sgid && !loadsOutside(node)) return
      if (node instanceof ActionTextAttachmentNode && node.sgid && namesFile(node.sgid)) return showFromHere(node)
      node.remove()
      if (brought) queueMicrotask(() => toast(LEFT_OUT))
    }
    return this.defineExtension({
      name: "datum/outside-files",
      register(editor) {
        refusals = new Refusals(editor, url)
        const stop = KINDS.flatMap(kind => [
          editor.registerNodeTransform(kind, check),
          editor.registerMutationListener(kind, mutations => refusals.returned(mutations), { skipInitialization: true })
        ])
        return () => stop.forEach(each => each())
      }
    })
  }
}

configure({ global: { extensions: [ OutsideFiles ] } })
