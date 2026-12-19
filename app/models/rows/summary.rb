# Per-column summary aggregations across all rows matching a view's filters
# (and per group when grouped), computed in one SQL query over the filtered
# relation so a 10,000-row table summarizes in a few milliseconds.
#
# Allowed functions depend on the field's type:
#   - numeric (number, currency, percent, autonumber, numeric formula/rollup):
#       none, count, filled, empty, sum, avg, min, max
#   - checkbox:
#       none, count, checked, unchecked, percent_checked
#   - everything else:
#       none, count, filled, empty
#
# Defaults (when the view has no saved choice for a field):
#   - primary field: count
#   - number, currency, percent, numeric formula/rollup: sum
#   - everything else (including autonumber): none
class Rows::Summary
  NUMERIC_TYPES = %w[number currency percent autonumber].freeze
  DEFAULT_SUM_TYPES = %w[number currency percent].freeze
  ARRAY_TYPES = %w[multi_select attachment link lookup].freeze

  NUMERIC_FUNCTIONS = %w[none count filled empty sum avg min max].freeze
  CHECKBOX_FUNCTIONS = %w[none count checked unchecked percent_checked].freeze
  DEFAULT_FUNCTIONS = %w[none count filled empty].freeze

  def self.numeric?(field)
    return true if field.type.in?(NUMERIC_TYPES)
    return true if field.type == "formula" && field.value_type.result_type == :number
    return true if field.type == "rollup" && field.value_type.value_kind == :number

    false
  end

  def self.functions_for(field)
    return CHECKBOX_FUNCTIONS if field.type == "checkbox"
    return NUMERIC_FUNCTIONS if numeric?(field)

    DEFAULT_FUNCTIONS
  end

  def self.default_for(field)
    return "count" if field.primary?
    return "sum" if field.type.in?(DEFAULT_SUM_TYPES)
    return "sum" if field.type.in?(%w[formula rollup]) && numeric?(field)

    "none"
  end

  def self.function_for(field, config)
    chosen = config.is_a?(Hash) ? config[field.key].to_s : ""
    allowed = functions_for(field)
    allowed.include?(chosen) ? chosen : default_for(field)
  end

  def self.valid_for?(field, fn)
    functions_for(field).include?(fn.to_s)
  end

  def initialize(rows, fields, config = {}, access: nil)
    @rows = rows
    @fields = fields
    @config = config.is_a?(Hash) ? config.stringify_keys : {}
    @shown = Computed::Shown.new(access) if access
  end

  # { field_key => { fn:, value: } } for every allowed field.
  def call
    plan = build_plan
    return {} if plan.empty?

    sql_exprs = [ "COUNT(*)" ] + plan.filter_map { it[:sql] }
    raw = @rows.reorder(nil).pick(*sql_exprs.map { Arel.sql(it) })
    values = Array(raw)
    total = values.first.to_i
    materialize(plan, total, values.drop(1))
  end

  # One summary hash per group, in the same order as Rows::Query#groups.
  def by_group(group_field, order_sql, limit:)
    plan = build_plan
    return [] if plan.empty?

    sql_exprs = [ "COUNT(*)" ] + plan.filter_map { it[:sql] }
    grouped = @rows.reorder(Arel.sql(order_sql))
      .group(Arel.sql(group_field.value_type.group_sql))
      .limit(limit)
      .pluck(*sql_exprs.map { Arel.sql(it) })
    grouped.map do |row_values|
      values = Array(row_values)
      materialize(plan, values.first.to_i, values.drop(1))
    end
  end

  private
    def build_plan
      @fields.filter_map do |field|
        next if @shown && !@shown.allowed?(field)

        fn = self.class.function_for(field, @config)
        { field: field, fn: fn, sql: aggregate_sql(field, fn) }
      end
    end

    def materialize(plan, total, agg_values)
      cursor = 0
      plan.each_with_object({}) do |entry, result|
        fn = entry[:fn]
        raw = if entry[:sql]
          value = agg_values[cursor]
          cursor += 1
          value
        end
        result[entry[:field].key] = { fn: fn, value: compute_value(fn, total, raw) }
      end
    end

    def compute_value(fn, total, raw)
      case fn
      when "none" then nil
      when "count" then total
      when "filled", "checked" then raw.to_i
      when "empty", "unchecked" then total - raw.to_i
      when "percent_checked"
        total.zero? ? 0.0 : (raw.to_f / total * 100.0).round(1)
      when "sum"
        raw.nil? ? 0 : clean_number(raw)
      when "avg", "min", "max"
        raw.nil? ? nil : clean_number(raw)
      end
    end

    # Avoids IEEE-754 display noise like 0.1 + 0.2 = 0.30000000000000004.
    def clean_number(raw)
      return raw if raw.is_a?(Integer)

      num = BigDecimal(raw.to_f, 12)
      num.frac.zero? ? num.to_i : num.to_f
    end

    def aggregate_sql(field, fn)
      case fn
      when "none", "count" then nil
      when "filled", "empty" then filled_sql(field)
      when "checked", "unchecked", "percent_checked" then checked_sql(field)
      when "sum" then numeric_sql(field, "SUM")
      when "avg" then numeric_sql(field, "AVG")
      when "min" then numeric_sql(field, "MIN")
      when "max" then numeric_sql(field, "MAX")
      end
    end

    def filled_sql(field)
      expr = field.value_type.sql
      if field.type == "checkbox"
        "SUM(CASE WHEN #{expr} = 1 THEN 1 ELSE 0 END)"
      elsif field.type.in?(ARRAY_TYPES)
        "SUM(CASE WHEN #{expr} IS NOT NULL AND #{expr} != '[]' THEN 1 ELSE 0 END)"
      else
        "SUM(CASE WHEN #{expr} IS NOT NULL AND #{expr} != '' THEN 1 ELSE 0 END)"
      end
    end

    def checked_sql(field)
      expr = field.value_type.sql
      "SUM(CASE WHEN #{expr} = 1 THEN 1 ELSE 0 END)"
    end

    def numeric_sql(field, func)
      expr = field.value_type.sql
      "#{func}(CASE WHEN typeof(#{expr}) IN ('integer', 'real') THEN #{expr} END)"
    end
end
