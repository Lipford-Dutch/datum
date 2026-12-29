# Pull event feed through the API (v0.2.0: GET /api/v1/events?after=).
# Every event is Access-checked and redacted at read time so an agent never
# learns of restricted pages, tables, or hidden linked fields. next_after is
# the last event looked at, so a poll never scans the same events twice;
# oldest_available is the oldest event still kept (Event::RETENTION).
# generation is changed by every restore: a place kept with another one is from
# other data, so the feed starts over, and says so (started_over).
class Api::Events < Api::Base
  BATCH = 200
  DEFAULT_LIMIT = 100
  MAXIMUM_LIMIT = 500
  MAXIMUM_SCAN = 5_000 # events looked at in one request, give or take a BATCH

  def list(params)
    params = input(params).only!(%w[after limit kind table_id generation])
    after = params.integer("after", range: 0..10**18) || 0
    generation = Workspace.current.feed_generation
    kept_with = params.string("generation")
    started_over = (kept_with.present? && kept_with != generation) || after > highest_given_out
    after = 0 if started_over
    limit = params.integer("limit", range: 1..MAXIMUM_LIMIT) || DEFAULT_LIMIT
    kinds = parse_kinds(params)
    table = params.key?("table_id") ? find_table(:view, params["table_id"]) : nil

    scope = Event.includes(:member).order(:id)
    scope = scope.where(table_id: table.id) if table
    scope = scope.where(kind: kinds) if kinds

    pages_cache = {}
    allowed_cache = {}
    fields_cache = {}
    shown = Computed::Shown.new(access)

    items = []
    has_more = false
    # The last event scanned, shown or not: ids only grow, so moving past one
    # the agent may not see tells it nothing, and the next poll starts there.
    scanned = after
    looked = 0
    newest = Event.maximum(:id) || 0 # read first: a filtered scan that ends has looked at every event to here

    loop do
      batch = scope.where("id > ?", scanned).limit(BATCH).to_a
      break if batch.empty?

      load_pages(batch, pages_cache)
      batch.each do |event|
        if visible?(event, pages_cache, allowed_cache)
          if items.size >= limit
            has_more = true
            break
          end
          items << serialize(event, fields_cache, shown)
        end
        scanned = event.id
      end

      break if has_more || batch.size < BATCH

      # A bounded scan: past MAXIMUM_SCAN events, the next poll goes on from here.
      looked += batch.size
      next if looked < MAXIMUM_SCAN

      has_more = true
      break
    end

    scanned = [ scanned, newest ].max unless has_more

    {
      "data" => items,
      "after" => after,
      "next_after" => scanned,
      "has_more" => has_more,
      "limit" => limit,
      "oldest_available" => Event.minimum(:id),
      "generation" => generation,
      "started_over" => started_over
    }
  end

  private
    # The highest id any event has had, kept or removed. next_after is never
    # past it, so a place that is comes from data a restore lost, and the feed
    # starts over for a client that sent no generation too.
    def highest_given_out
      Event.connection.select_value("SELECT seq FROM sqlite_sequence WHERE name = 'events'").to_i
    end

    def parse_kinds(params)
      return nil unless params.key?("kind")

      raw = params.string("kind", required: true)
      list = raw.split(",").map(&:strip).reject(&:empty?).uniq
      refuse!([ { "message" => "kind must name one or more event kinds.", "field" => "kind" } ]) if list.empty?
      unknown = list - Event::KINDS
      if unknown.any?
        refuse!([ { "message" => "#{unknown.first.truncate(40)} is not an event kind. Kinds: #{Event::KINDS.join(", ")}.", "field" => "kind" } ])
      end
      list
    end

    def load_pages(batch, pages_cache)
      ids = batch.flat_map { [ it.page_id, it.table_id ] }.compact.uniq - pages_cache.keys
      return if ids.empty?

      found = Page.where(id: ids).index_by(&:id)
      ids.each { |id| pages_cache[id] = found[id] }
    end

    def visible?(event, pages_cache, allowed_cache)
      target_id = event.kind == "row.deleted" && event.table_id ? event.table_id : event.page_id
      return allowed_cache[target_id] if allowed_cache.key?(target_id)

      page = pages_cache[target_id]
      allowed_cache[target_id] = !!(page && access.allow?(:view, page))
    end

    def serialize(event, fields_cache, shown)
      payload = redact_payload(event, fields_cache, shown)
      data = {
        "id" => event.id,
        "kind" => event.kind,
        "page_id" => event.page_id,
        "table_id" => event.table_id,
        "actor" => json.member(event.member),
        "payload" => payload,
        "created_at" => event.created_at&.utc&.iso8601
      }
      if (url = json.page_url(event.page_id))
        data["url"] = url
      end
      data
    end

    def redact_payload(event, fields_cache, shown)
      payload = event.payload.is_a?(Hash) ? event.payload.deep_dup : {}
      if event.table_id && payload["fields"].is_a?(Array)
        table_fields = fields_cache[event.table_id] ||= Field.where(table_id: event.table_id).index_by(&:key)
        payload["fields"] = payload["fields"].select do |key|
          field = table_fields[key]
          field.nil? || shown.allowed?(field)
        end
      end
      payload
    end
end
