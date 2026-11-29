// THROWAWAY PROTOTYPE. Variant B: Tabulator 6.7.1 (MIT) as an ES module from a
// CDN, no bundler. Same server: remote sort and filter, rows loaded as you scroll.
import { TabulatorFull as Tabulator } from "https://unpkg.com/tabulator-tables@6.7.1/dist/js/tabulator_esm.min.js"

const EDITORS = { number: "number", currency: "number", checkbox: "tickCross", date: "date", select: "list" }
const STATUSES = ["Lead", "Quoted", "Scheduled", "Working", "Done", "Invoiced"]

export function mount(root, fields, setStat) {
  let q = ""
  const columns = fields.map((f, i) => ({
    title: f.name, field: f.id, width: i === 0 ? 220 : 140, frozen: i === 0,
    hozAlign: f.type === "number" || f.type === "currency" ? "right" : "left",
    formatter: f.type === "currency" ? "money" : f.type === "checkbox" ? "tickCross" : "plaintext",
    formatterParams: f.type === "currency" ? { symbol: "$" } : {},
    editor: f.type === "link" || f.type === "multi_select" ? false : EDITORS[f.type] || "input",
    editorParams: f.type === "select" ? { values: STATUSES } : {}
  }))

  // ?local=1 loads every row once and sorts in the browser (Tabulator's fast path).
  const local = new URLSearchParams(location.search).has("local")
  const all = local ? fetch("/rows?limit=20000").then(r => r.json()).then(d => d.rows.map(r => ({ id: r.id, ...r.vals }))) : null

  return new Promise(async resolve => {
    const table = new Tabulator(root, local ? { height: "100%", index: "id", columns, rowHeight: 32, data: await all } : {
      height: "100%", index: "id", columns, rowHeight: 32,
      ajaxURL: "/rows", progressiveLoad: "scroll", paginationSize: 200,
      sortMode: "remote", filterMode: "remote",
      // Translate Tabulator's page requests into the prototype's offset API.
      ajaxRequestFunc: async (url, _config, params) => {
        const t = performance.now()
        const p = new URLSearchParams({ offset: ((params.page || 1) - 1) * 200, limit: 200, q })
        if (params.sort?.[0]) { p.set("sort", params.sort[0].field); p.set("dir", params.sort[0].dir) }
        const data = await (await fetch(url + "?" + p)).json()
        setStat(`${data.total.toLocaleString()} rows · block of 200: database ${data.db_ms} ms, round trip ${Math.round(performance.now() - t)} ms · ${table.getDataCount()} rows loaded so far`)
        return { last_page: Math.ceil(data.total / 200), data: data.rows.map(r => ({ id: r.id, ...r.vals })) }
      }
    })
    table.on("cellEdited", cell => {
      const t = performance.now()
      fetch("/cell", { method: "POST", body: JSON.stringify({ id: cell.getRow().getIndex(), field: cell.getField(), value: cell.getValue() }) })
        .then(() => setStat(`saved in ${Math.round(performance.now() - t)} ms`))
    })
    table.on("tableBuilt", () => resolve({
      filter(text) { q = text; table.setData() },
      remoteEdit({ id, field, value, by }) {
        if (by === "you" || !table.getRow(id)) return
        table.updateData([{ id, [field]: value }])
      },
      scroller: root.querySelector(".tabulator-tableholder"),
      rowsInDom: () => root.querySelectorAll(".tabulator-row").length,
      table
    }))
  })
}
