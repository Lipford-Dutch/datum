module Formula
  # A field as the engine sees it: a stable id, its current name and its type.
  # `type` is a datum field type (:number, :single_select, :lookup...) or one
  # of the formula value types (:number, :text, :boolean, :date, :datetime,
  # :list, :any).
  Field = Data.define(:id, :name, :type) do
    def initialize(id:, name:, type: :any)
      super
    end

    def value_type
      Field::VALUE_TYPES.fetch(type.to_s.to_sym, :any)
    end
  end

  class Field
    # What kind of value each datum field type gives a formula.
    VALUE_TYPES = {
      text: :text, long_text: :text, single_select: :text, url: :text, email: :text, phone: :text,
      number: :number, currency: :number, percent: :number, autonumber: :number,
      checkbox: :boolean, boolean: :boolean,
      date: :date, datetime: :datetime, created_time: :datetime, updated_time: :datetime,
      multi_select: :list, lookup: :list, link: :list, attachment: :list, list: :list
    }.freeze
  end
end
