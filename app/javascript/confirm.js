import { element } from "grid/menu"

// Asks before doing something that cannot be undone, in datum's own dialog
// rather than the browser's (a desktop shell may draw none). Answers a
// promise of whether the member said yes; Escape and Cancel say no, and
// Cancel has the focus. The first question of text is the title.
//
// opened is given the open dialog's say(text), to change what is said under
// the question, and answer("yes"), to answer it when it need not be asked.
// answered is told yes or no as the dialog closes, before the promise is.
//
//   if (!await confirm("Clear 1,200 cells?", { action: "Clear" })) return
let count = 0

export function confirm(text, { action = "Continue", danger = true, opened = null, answered = null } = {}) {
  const end = text.indexOf("? ")
  const question = end < 0 ? text : text.slice(0, end + 1)
  const rest = end < 0 ? "" : text.slice(end + 2).trim()
  const id = `confirm-${++count}`
  const dialog = element("dialog", { className: "dialog dialog--confirm", "aria-labelledby": `${id}-title`, "aria-describedby": rest ? `${id}-text` : null },
    element("h1", { id: `${id}-title`, className: "dialog__title", text: question }),
    rest && element("p", { id: `${id}-text`, className: "dialog__text", "aria-live": "polite", text: rest }),
    element("form", { method: "dialog", className: "dialog__actions" },
      element("button", { className: "button", value: "", autofocus: true, text: "Cancel" }),
      element("button", { className: `button ${danger ? "button--danger" : "button--primary"}`, value: "yes", text: action })))
  document.body.append(dialog)
  return new Promise(resolve => {
    // Turbo would send the form itself; it only closes the dialog.
    dialog.querySelector("form").dataset.turbo = "false"
    // Answered as soon as the dialog closes. The browser's own "close" event
    // comes a moment later, and what the member does in between is new.
    let open = true
    const close = value => {
      if (!open) return
      open = false
      dialog.close(value)
      dialog.remove()
      answered?.(value === "yes")
      resolve(value === "yes")
    }
    dialog.addEventListener("submit", event => {
      event.preventDefault()
      close(event.submitter?.value)
    })
    dialog.addEventListener("cancel", event => {
      event.preventDefault()
      close()
    })
    dialog.addEventListener("close", () => close(dialog.returnValue))
    dialog.showModal()
    opened?.({
      say: words => { 
        const said = dialog.querySelector(".dialog__text")
        if (said && said.textContent !== words) said.textContent = words
       },
      answer: close
    })
  })
}

// For Turbo: data-turbo-confirm asks here. The button's own words name the
// action ("Delete"), unless it says others (data-turbo-confirm-label).
export function confirmForTurbo(text, form, submitter) {
  const label = submitter?.dataset.turboConfirmLabel || form?.dataset.turboConfirmLabel || submitter?.textContent?.trim() || submitter?.value
  return confirm(text, { action: label || "Continue", danger: !/button--primary/.test(submitter?.className || "") })
}
