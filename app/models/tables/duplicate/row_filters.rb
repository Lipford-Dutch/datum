# Part of Tables::Duplicate: a copied view's conditions that name rows of the
# table itself (has_any_of or has_none_of on a link to itself, by row id).
# Copied as they are they would name the source's rows, so the view gets its
# filters without them; once the rows are copied (Tables::Duplicate::Rows)
# they come back naming the copied rows, through the task's row map. A copy
# without rows leaves them out, and says so.
module Tables::Duplicate::RowFilters
  OPERATORS = %w[has_any_of has_none_of].freeze

  # The keys (the copy's) of the conditions on keys that name rows.
  def self.named(filters, keys)
    Array(filters).flat_map do |filter|
      next [] unless filter.is_a?(Hash)
      next named(filter["any"], keys) if filter.key?("any")

      held?(filter, keys) ? [ filter["field"] ] : []
    end
  end

  # The filters without those conditions.
  def self.without(filters, keys) = rewrite(filters) { held?(it, keys) ? nil : it }

  # The filters with the ids in those conditions mapped ({ source id => copy
  # id }, as text); a condition left with no rows goes.
  def self.mapped(filters, keys, map)
    rewrite(filters) do |filter|
      next filter unless held?(filter, keys)

      ids = Array(filter["value"]).filter_map { map[it.to_s] }
      filter.merge("value" => ids) if ids.any?
    end
  end

  def self.held?(filter, keys) = filter["field"].in?(keys) && filter["op"].in?(OPERATORS)

  # Each condition through the block (nil drops it); an "any" group left empty goes.
  def self.rewrite(filters, &block)
    Array(filters).filter_map do |filter|
      next unless filter.is_a?(Hash)
      next yield(filter) unless filter.key?("any")

      kept = rewrite(filter["any"], &block)
      { "any" => kept } if kept.any?
    end
  end
  private_class_method :held?, :rewrite
end
