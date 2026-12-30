import { ActionTextAttachmentNode } from "lexxy"
import { toast } from "toast"

// datum keeps only files uploaded to it (Page::Body::Attachments), and never
// loads one from another site. A picture or video that comes along with text
// pasted from a web page is left out before it is drawn, so the text around
// it saves, and the member is told how to add it. A pasted picture that
// brings its own file is uploaded and has a signed id, as every kept file has.
document.addEventListener("lexxy:initialize", ({ target }) => {
  target.editor.registerNodeTransform(ActionTextAttachmentNode, node => {
    if (node.sgid || node.uploadError) return
    node.remove()
    queueMicrotask(() => toast("A picture or video from another site was left out. To add it, save it to your device, then upload it here."))
  })
})
