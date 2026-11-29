# A row's field values: one JSON object in vals, keyed by field key. Rows::Write
# is the only code that changes it, and it does so in SQL (merging the keys
# that changed), so vals has no writer here at all.
module Page::Row
  extend ActiveSupport::Concern

  included do
    # The files of the row's attachment fields; their signed ids are in vals.
    has_many_attached :files
  end

  # { field key => stored value }, read from vals.
  def values
    @values ||= vals.present? ? JSON.parse(vals) : {}
  end

  def value(field) = field.value_type.read(self)

  def vals=(_)
    raise NoMethodError, "a row's values change only through Rows::Write"
  end

  def reload(*)
    @values = nil
    super
  end
end
