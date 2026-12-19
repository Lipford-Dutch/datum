# Fields named in an API request, by key ("f12") or by name ("Price",
# ignoring capitals), turned into the keys the write path and the query
# take. A key wins over a name; a name that is no field of the table is
# refused with a sentence naming it.
class Api::FieldRefs
  def initialize(fields)
    @fields = fields
    @by_key = fields.index_by(&:key)
    @by_name = fields.index_by { it.name.downcase }
  end

  def find(ref)
    return unless ref.is_a?(String) || ref.is_a?(Symbol)

    text = ref.to_s
    @by_key[text] || @by_name[text.squish.downcase]
  end

  def find!(ref)
    find(ref) || raise(Api::Error.invalid([ { "message" => "This table has no field #{ref.to_s.truncate(40).inspect}.", "field" => ref.to_s.truncate(40) } ]))
  end

  # { key or name => value } to { key => value }. Two names for one field are refused.
  def values(given, name: "values")
    raise Api::Error.invalid([ "#{name} must be an object of fields (by key or name) and values." ]) unless given.is_a?(Hash)

    given.each_with_object({}) do |(ref, value), keyed|
      key = find!(ref).key
      raise Api::Error.invalid([ { "message" => "#{find(ref).name} is named twice in #{name}.", "field" => key } ]) if keyed.key?(key)

      keyed[key] = value
    end
  end

  # Filters or sorts as Rows::Query takes them, with each "field" a key.
  # Anything not a list of objects goes on to Rows::Query, which refuses it.
  def query_list(list)
    return list unless list.is_a?(Array) && list.all? { it.is_a?(Hash) }

    list.map do |item|
      item = item.stringify_keys
      next item.merge("any" => query_list(item["any"])) if item.key?("any") # a group of filters (#77)

      item.key?("field") ? item.merge("field" => find!(item["field"]).key) : item
    end
  end

  # The table's fields as every row answer names them: key, name and type.
  def self.names(fields) = fields.map { { "key" => it.key, "name" => it.name, "type" => it.type } }
end
