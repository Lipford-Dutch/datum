# How every API list is paged: offset (from 0) and limit (1 to maximum,
# DEFAULT when not given); every list answers with its total.
class Api::Paging
  DEFAULT = 100
  MAXIMUM = 500
  MAXIMUM_OFFSET = 10_000_000

  attr_reader :offset, :limit

  def initialize(input, maximum: MAXIMUM)
    @offset = input.integer("offset", range: 0..MAXIMUM_OFFSET) || 0
    @limit = input.integer("limit", range: 1..maximum) || [ DEFAULT, maximum ].min
  end

  # The one shape of a list.
  def list(data, total) = { "data" => data, "total" => total, "offset" => offset, "limit" => limit }

  def page(scope) = scope.offset(offset).limit(limit)
end
