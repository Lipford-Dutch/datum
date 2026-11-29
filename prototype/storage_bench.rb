# THROWAWAY PROTOTYPE. Question: is "rows as pages with JSON values" fast
# enough in SQLite at 10,000 rows (and how far past it)?
# Run: ruby prototype/storage_bench.rb
require_relative "seed"
require "benchmark"
require "tmpdir"

def time(db, label, sql, args = [], n: 20)
  rows = nil
  ms = (1..n).map { Benchmark.realtime { rows = db.execute(sql, args) } * 1000 }.sort
  printf("  %-58s median %7.2f ms   worst %7.2f ms   (%d rows)\n", label, ms[n / 2], ms[-1], rows.size)
end

def run(rows, jsonb)
  path = File.join(Dir.tmpdir, "datum-proto-#{rows}-#{jsonb}.sqlite3")
  db = nil
  build = Benchmark.realtime { db = Seed.build(path, rows: rows, jsonb: jsonb) }
  j = jsonb ? "json(vals)" : "vals"
  puts "\n== #{rows} rows, 30 fields, #{jsonb ? "JSONB blob" : "JSON text"} (#{(File.size(path) / 1e6).round(1)} MB, seeded in #{build.round(1)} s)"

  time(db, "window: 100 rows by position, offset 5000", "SELECT id, #{j} FROM pages WHERE parent_id = 1 ORDER BY position LIMIT 100 OFFSET 5000")
  time(db, "filter number > x, sort by text, first 100", "SELECT id, #{j} FROM pages WHERE parent_id = 1 AND vals ->> '$.f3' > 400 ORDER BY vals ->> '$.f1' LIMIT 100")
  time(db, "filter select = 'Done', sort by date desc, first 100", "SELECT id, #{j} FROM pages WHERE parent_id = 1 AND vals ->> '$.f2' = 'Done' ORDER BY vals ->> '$.f5' DESC LIMIT 100")
  time(db, "text contains 'roof' in long text, first 100", "SELECT id, #{j} FROM pages WHERE parent_id = 1 AND vals ->> '$.f8' LIKE '%roof%' LIMIT 100")
  time(db, "sort whole table by currency, offset 9000 of result", "SELECT id, #{j} FROM pages WHERE parent_id = 1 ORDER BY vals ->> '$.f4' LIMIT 100 OFFSET #{[rows - 1000, 0].max}")
  time(db, "count of filtered rows (for the footer)", "SELECT count(*) FROM pages WHERE parent_id = 1 AND vals ->> '$.f3' > 400")
  time(db, "board: count per status", "SELECT vals ->> '$.f2', count(*) FROM pages WHERE parent_id = 1 GROUP BY 1")
  time(db, "calendar: rows due in one month", "SELECT id, title FROM pages WHERE parent_id = 1 AND vals ->> '$.f5' BETWEEN '2026-07-01' AND '2026-07-31'")
  time(db, "rollup via links table: sum price per customer (all)", "SELECT l.to_id, sum(p.vals ->> '$.f4') FROM links l JOIN pages p ON p.id = l.from_id WHERE l.field_id = 'f7' GROUP BY l.to_id")
  time(db, "rollup via json_each on the link array (all)", "SELECT e.value, sum(p.vals ->> '$.f4') FROM pages p, json_each(p.vals, '$.f7') e WHERE p.parent_id = 1 GROUP BY e.value")
  time(db, "rollup for one customer via links table", "SELECT sum(p.vals ->> '$.f4') FROM links l JOIN pages p ON p.id = l.from_id WHERE l.field_id = 'f7' AND l.to_id = 105")
  time(db, "whole table as JSON (send everything to the browser)", "SELECT id, #{j} FROM pages WHERE parent_id = 1", n: 5)
  bytes = db.execute("SELECT sum(length(#{j})) FROM pages WHERE parent_id = 1")[0][0]
  puts "  whole-table payload: #{(bytes / 1e6).round(1)} MB of JSON before compression"

  set = jsonb ? "jsonb_set(vals, '$.f3', ?)" : "json_set(vals, '$.f3', ?)"
  ms = (1..200).map { |i| Benchmark.realtime { db.execute("UPDATE pages SET vals = #{set} WHERE id = ?", [i, 1_000_000 + i]) } * 1000 }.sort
  printf("  %-58s median %7.2f ms   worst %7.2f ms\n", "edit one cell (json_set, own transaction)", ms[100], ms[-1])

  db.execute("CREATE INDEX px_f4 ON pages (parent_id, vals ->> '$.f4')")
  db.execute("CREATE INDEX px_f2_f5 ON pages (parent_id, vals ->> '$.f2', vals ->> '$.f5')")
  puts "  -- after adding expression indexes on f4 and (f2, f5)"
  time(db, "sort whole table by currency, offset 9000 of result", "SELECT id, #{j} FROM pages WHERE parent_id = 1 ORDER BY vals ->> '$.f4' LIMIT 100 OFFSET #{[rows - 1000, 0].max}")
  time(db, "filter select = 'Done', sort by date desc, first 100", "SELECT id, #{j} FROM pages WHERE parent_id = 1 AND vals ->> '$.f2' = 'Done' ORDER BY vals ->> '$.f5' DESC LIMIT 100")
  db.close
end

puts "SQLite #{SQLite3::SQLITE_VERSION}"
[[10_000, false], [10_000, true], [100_000, false]].each { |rows, jsonb| run(rows, jsonb) }
