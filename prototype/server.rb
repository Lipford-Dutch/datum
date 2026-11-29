# THROWAWAY PROTOTYPE. Question: which grid approach holds up at 10,000 rows
# under server-side sort and filter, cell edits and live updates?
# Run: ruby prototype/server.rb   then open http://localhost:4567
require_relative "seed"
require "webrick"
require "tmpdir"

ROWS = (ENV["ROWS"] || 10_000).to_i
PATH = File.join(Dir.tmpdir, "datum-proto-grid.sqlite3")
Seed.build(PATH, rows: ROWS).close
LOCK = Mutex.new
DB = SQLite3::Database.new(PATH)
FIELD_IDS = Seed::FIELDS.map(&:first)
CLIENTS = []
SIM = { on: false }

def query(sql, args = []) = LOCK.synchronize { DB.execute(sql, args) }

def broadcast(event)
  line = "data: #{JSON.generate(event)}\n\n"
  CLIENTS.dup.each { |q| q << line }
end

def set_cell(id, field, value, by)
  raise "bad field" unless FIELD_IDS.include?(field)
  query("UPDATE pages SET vals = json_set(vals, '$.#{field}', json(?)) WHERE id = ?", [JSON.generate(value), id])
  broadcast(id: id, field: field, value: value, by: by)
end

# "Another member" editing visible rows, to test live updates.
Thread.new do
  rng = Random.new
  loop do
    sleep 0.4
    next unless SIM[:on]
    set_cell(1_000_000 + rng.rand(40), %w[f3 f4].sample, rng.rand(1..999), "someone else")
  end
end

server = WEBrick::HTTPServer.new(Port: (ENV["PORT"] || 4567).to_i, AccessLog: [], Logger: WEBrick::Log.new($stderr, WEBrick::Log::WARN))
server.mount("/", WEBrick::HTTPServlet::FileHandler, File.join(__dir__, "public"))

server.mount_proc("/fields") do |_, res|
  res["Content-Type"] = "application/json"
  res.body = JSON.generate(Seed::FIELDS.map { |id, name, type| { id: id, name: name, type: type } })
end

server.mount_proc("/rows") do |req, res|
  q = req.query
  where = ["parent_id = 1"]
  args = []
  if (text = q["q"]) && !text.empty?
    where << "title LIKE ?"
    args << "%#{text}%"
  end
  sort = FIELD_IDS.include?(q["sort"]) ? "vals ->> '$.#{q["sort"]}' #{q["dir"] == "desc" ? "DESC" : "ASC"}, id" : "position"
  limit = [(q["limit"] || 200).to_i, 20_000].min
  t = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  total = query("SELECT count(*) FROM pages WHERE #{where.join(" AND ")}", args)[0][0]
  rows = query("SELECT id, vals FROM pages WHERE #{where.join(" AND ")} ORDER BY #{sort} LIMIT ? OFFSET ?", args + [limit, q["offset"].to_i])
  ms = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - t) * 1000).round(2)
  res["Content-Type"] = "application/json"
  res["Server-Timing"] = "db;dur=#{ms}"
  res.body = %({"total":#{total},"db_ms":#{ms},"rows":[#{rows.map { |id, vals| %({"id":#{id},"vals":#{vals}}) }.join(",")}]})
end

server.mount_proc("/cell") do |req, res|
  body = JSON.parse(req.body)
  set_cell(body["id"], body["field"], body["value"], body["by"] || "you")
  res.body = "{}"
end

server.mount_proc("/simulate") do |req, res|
  SIM[:on] = req.query["on"] == "1"
  res.body = JSON.generate(SIM)
end

server.mount_proc("/events") do |_, res|
  queue = Queue.new
  CLIENTS << queue
  res["Content-Type"] = "text/event-stream"
  res["Cache-Control"] = "no-cache"
  res.chunked = true
  res.body = proc do |out|
    out.write(": hello\n\n")
    loop { out.write(queue.pop) }
  rescue StandardError
    nil
  ensure
    CLIENTS.delete(queue)
  end
end

trap("INT") { server.shutdown }
puts "datum grid prototype: http://localhost:#{server.config[:Port]}  (#{ROWS} rows)"
server.start
