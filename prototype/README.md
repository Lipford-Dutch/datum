# Prototype (throwaway)

Lives only on the branch `prototype/grid-and-storage`. Not production code; no
tests, no error handling. It answered two questions from `docs/PLAN.md` §5 on
2026-11-29. The verdicts are in `docs/RESEARCH.md` on `main`.

Needs Ruby with the `sqlite3` and `webrick` gems.

```bash
ruby prototype/storage_bench.rb     # is JSON row storage fast enough?
ruby prototype/server.rb            # grid variants at http://localhost:4567
node prototype/measure.mjs          # frame timings (PLAYWRIGHT_DIR=<path to the playwright module>)
```

Grid variants, switched from the page header:
- `?grid=hand`: a hand-written virtual grid in plain JS.
- `?grid=tabulator`: Tabulator 6.7.1 loading rows as you scroll.
- `?grid=tabulator&local=1`: Tabulator with every row in the browser.

Tick "Someone else is editing" to watch live updates arrive.
