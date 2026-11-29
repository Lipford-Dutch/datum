# THROWAWAY PROTOTYPE. Builds a scratch SQLite file shaped like ADR 0001:
# every row is a page, field values sit in one JSON column keyed by field id.
require "sqlite3"
require "json"

module Seed
  FIELDS = [
    ["f1", "Name", "text"], ["f2", "Status", "select"], ["f3", "Qty", "number"],
    ["f4", "Price", "currency"], ["f5", "Due", "date"], ["f6", "Paid", "checkbox"],
    ["f7", "Customer", "link"], ["f8", "Notes", "long_text"], ["f9", "Email", "email"],
    ["f10", "Tags", "multi_select"]
  ] + (11..30).map { |i| ["f#{i}", "Extra #{i}", i.odd? ? "number" : "text"] }

  STATUSES = %w[Lead Quoted Scheduled Working Done Invoiced]
  WORDS = %w[deck fence roof kitchen bath siding gutter window door floor paint drywall porch shed garage]

  def self.build(path, rows:, jsonb: false)
    File.delete(path) if File.exist?(path)
    db = SQLite3::Database.new(path)
    db.execute_batch <<~SQL
      PRAGMA journal_mode = WAL; PRAGMA synchronous = NORMAL;
      CREATE TABLE pages (
        id INTEGER PRIMARY KEY, parent_id INTEGER, kind TEXT NOT NULL,
        title TEXT, position REAL, vals #{jsonb ? "BLOB" : "TEXT"}, updated_at TEXT);
      CREATE INDEX pages_parent ON pages (parent_id, position);
      CREATE TABLE fields (id TEXT PRIMARY KEY, table_id INTEGER, name TEXT, type TEXT, position INTEGER);
      CREATE TABLE links (field_id TEXT, from_id INTEGER, to_id INTEGER, PRIMARY KEY (field_id, from_id, to_id));
      CREATE INDEX links_to ON links (field_id, to_id);
    SQL
    rng = Random.new(42)
    db.transaction do
      db.execute("INSERT INTO pages (id, kind, title) VALUES (1, 'table', 'Jobs'), (2, 'table', 'Customers')")
      FIELDS.each_with_index { |(id, name, type), i| db.execute("INSERT INTO fields VALUES (?,?,?,?,?)", [id, 1, name, type, i]) }
      customers = [rows / 10, 10].max
      customers.times { |i| db.execute("INSERT INTO pages (id, parent_id, kind, title, position, vals) VALUES (?,?,?,?,?,?)", [100 + i, 2, "row", "Customer #{i}", i, "{}"]) }
      ins = db.prepare("INSERT INTO pages (id, parent_id, kind, title, position, vals, updated_at) VALUES (?,?,?,?,?,#{jsonb ? "jsonb(?)" : "?"},?)")
      link = db.prepare("INSERT INTO links VALUES ('f7', ?, ?)")
      rows.times do |i|
        id = 1_000_000 + i
        cust = 100 + rng.rand(customers)
        vals = {
          "f1" => "#{WORDS.sample(random: rng)} #{WORDS.sample(random: rng)} #{i}",
          "f2" => STATUSES.sample(random: rng), "f3" => rng.rand(1..500),
          "f4" => (rng.rand * 20_000).round(2),
          "f5" => (Time.at(1_780_000_000 + rng.rand(365) * 86_400)).strftime("%Y-%m-%d"),
          "f6" => rng.rand < 0.4, "f7" => [cust],
          "f8" => WORDS.sample(12, random: rng).join(" "), "f9" => "person#{i}@example.com",
          "f10" => STATUSES.sample(2, random: rng)
        }
        (11..30).each { |n| vals["f#{n}"] = n.odd? ? rng.rand(10_000) : WORDS.sample(random: rng) }
        ins.execute([id, 1, "row", vals["f1"], i, JSON.generate(vals), "2026-11-29"])
        link.execute([id, cust])
      end
    end
    db
  end
end
