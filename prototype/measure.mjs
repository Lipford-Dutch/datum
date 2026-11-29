// THROWAWAY PROTOTYPE. Drives both grid variants in headless Chromium and
// prints comparable numbers. Run with the server up: node prototype/measure.mjs
import { createRequire } from "node:module"
const require = createRequire(process.env.PLAYWRIGHT_DIR + "/")
const { chromium } = require("playwright")

const BASE = process.env.BASE || "http://localhost:4567"
const rowSel = { hand: ".hg-row:not(.loading)", tabulator: ".tabulator-row" }

async function run(variant, local = false) {
  const browser = await chromium.launch()
  const page = await browser.newPage({ viewport: { width: 1440, height: 900 } })
  const errors = []
  page.on("pageerror", e => errors.push(e.message))
  const out = { variant: variant + (local ? " (all rows in the browser)" : "") }

  let t = Date.now()
  await page.goto(`${BASE}/?grid=${variant}${local ? "&local=1" : ""}`)
  await page.waitForSelector(rowSel[variant])
  out.first_rows_ms = Date.now() - t

  // Scroll at a steady speed for 5 seconds and record every frame.
  // 96px a frame is a fast wheel flick; 960px is dragging the scrollbar.
  for (const px of [96, 960]) {
    await page.evaluate(() => { window.protoGrid.scroller.scrollTop = 0 })
    out["scroll_" + px + "px"] = await page.evaluate(px => new Promise(resolve => {
      const el = window.protoGrid.scroller, frames = [], start = performance.now()
      let last = start, blank = 0
      const step = now => {
        frames.push(now - last); last = now
        el.scrollTop += px
        if (document.querySelector(".hg-row.loading")) blank++
        if (now - start < 5000) return requestAnimationFrame(step)
        frames.sort((a, b) => a - b)
        resolve({
          frames: frames.length, median_ms: +frames[frames.length >> 1].toFixed(1),
          p95_ms: +frames[Math.floor(frames.length * 0.95)].toFixed(1), worst_ms: +frames.at(-1).toFixed(1),
          over_33ms: frames.filter(f => f > 33).length, frames_with_unloaded_rows: blank,
          reached_row: Math.round(el.scrollTop / 32), rows_in_dom: window.protoGrid.rowsInDom()
        })
      }
      requestAnimationFrame(step)
    }), px)
  }

  // How long until row 9,000 is on screen with its data?
  t = Date.now()
  if (variant === "hand") {
    await page.evaluate(() => { window.protoGrid.scroller.scrollTop = 9000 * 32 })
    await page.waitForFunction(() => { const r = document.querySelector('.hg-row[data-r="9005"]'); return r && !r.classList.contains("loading") })
  } else {
    await page.evaluate(async () => {
      const g = window.protoGrid
      if (g.table.getDataCount() >= 9000) { g.table.scrollToRow(1009000, 'top', true); await new Promise(r => setTimeout(r, 50)) }
      while (g.table.getDataCount() < 9000) { g.scroller.scrollTop = g.scroller.scrollHeight; await new Promise(r => setTimeout(r, 20)) }
    })
  }
  out.jump_to_row_9000_ms = Date.now() - t

  out.dom_nodes = await page.evaluate(() => document.querySelectorAll("*").length)
  out.js_heap_mb = +(await page.evaluate(() => performance.memory.usedJSHeapSize / 1e6)).toFixed(1)

  // Live updates: another member edits rows 0-39 a few times a second.
  if (local) { await browser.close(); return out }
  await page.reload()
  await page.waitForSelector(rowSel[variant])
  const read = () => page.evaluate(v => [...document.querySelectorAll(v === "hand" ? ".hg-row" : ".tabulator-row")].slice(0, 25).map(r => r.textContent).join("|"), variant)
  const before = await read()
  await page.evaluate(() => fetch("/simulate?on=1"))
  await page.waitForTimeout(2500)
  await page.evaluate(() => fetch("/simulate?on=0"))
  out.live_updates_seen = (await read()) !== before

  out.errors = errors
  await browser.close()
  return out
}

for (const v of ["hand", "tabulator"]) console.log(JSON.stringify(await run(v), null, 1))
console.log(JSON.stringify(await run("tabulator", true), null, 1))
