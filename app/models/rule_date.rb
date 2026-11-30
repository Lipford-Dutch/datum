# A date value a "date arrives" rule has fired for, on one row (M12): one
# line per rule, row and value, so the rule fires once per row per date,
# and again when the row's date changes to a new value.
class RuleDate < ApplicationRecord
  belongs_to :rule
  belongs_to :row, class_name: "Page"
end
