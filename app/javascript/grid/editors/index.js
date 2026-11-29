import { TextEditor, NumberEditor, DateEditor } from "grid/editors/input"
import { LongTextEditor } from "grid/editors/long_text"
import { ListEditor, MultiListEditor, PersonEditor } from "grid/editors/list"
import { AttachmentEditor } from "grid/editors/attachment"

// The editors a cell type can name (grid/cells). M6 adds its own here.
const editors = {
  text: TextEditor,
  number: NumberEditor,
  date: DateEditor,
  long_text: LongTextEditor,
  choice: ListEditor,
  choices: MultiListEditor,
  person: PersonEditor,
  attachment: AttachmentEditor
}

export function registerEditor(name, editor) {
  editors[name] = editor
}

export function editorFor(name) {
  return editors[name]
}
