# A named, typed attribute that every row of a table has. A row's value for
# a field lives in the row's vals under the field's key ("f" and its id: set
# once, never reused after the field is deleted), so renaming a field touches
# no row. The first field is the primary field: always text, never deleted or
# retyped, and its value is the row's title.
#
# Changing a table's fields goes through Fields::Shape; this model only holds
# the definition and its own rules.
class Field < ApplicationRecord
  self.inheritance_column = nil # "type" is the field type, not Rails' single table inheritance

  # The registry of field types: each name is a class in Field::Types (for
  # "single_select", Field::Types::SingleSelect). A new type is a new class
  # and a new name here; no existing type changes.
  TYPES = %w[
    text long_text number currency percent checkbox date single_select multi_select
    person url email phone attachment autonumber created_time updated_time
    link lookup rollup formula
  ].freeze

  # M6: the types whose values datum works out from other values (shown with
  # the accent colour, never typed into). A link is typed into, but its
  # value is also the source of truth for the links table and its partner.
  COMPUTED = %w[lookup rollup formula].freeze

  NAME_MAXIMUM = 100
  KEY_FORMAT = /\Af[0-9]+\z/

  belongs_to :table, class_name: "Page"

  attribute :options, :json, default: -> { {} }

  normalizes :name, with: -> { it.to_s.squish }

  validates :name, presence: { message: "is needed" }, length: { maximum: NAME_MAXIMUM }
  validates :type, inclusion: { in: TYPES, message: "is not a field type" }
  validates :key, format: { with: KEY_FORMAT }, allow_nil: true
  validate :name_unique_in_table

  after_create { update_column(:key, "f#{id}") }
  # M12: a rule that names a deleted field is switched off, saying so,
  # however the field goes (deleted, a link's partner, a linked table deleted for good).
  before_destroy { Rules::Breaks.field_deleted(self) }

  scope :ordered, -> { order(:position, :id) }

  # The class for a type name, or nil for one that is not registered.
  def self.type_class(name)
    "Field::Types::#{name.camelize}".constantize if name.to_s.in?(TYPES)
  end

  # This field's type, bound to it: casts, validates and formats its values.
  def value_type
    type_class = self.class.type_class(type)
    @value_type = type_class.new(self) unless @value_type.instance_of?(type_class)
    @value_type
  end

  def reload(*)
    @value_type = nil
    super
  end

  def computed? = type.in?(COMPUTED)

  def link? = type == "link"

  # The definition, as stored in the change log and sent to the grid.
  def definition
    { "name" => name, "type" => type, "options" => options }
  end

  # cell names how the grid draws and edits the value (its cell registry);
  # operators and sortable say what a view may filter and sort it by.
  def as_json(*)
    type = value_type
    { id: id, key: key, name: name, type: self.type, position: position, primary: primary?, options: type.public_options,
      cell: type.cell, system: type.system?, computed: computed?, operators: type.operators, sortable: type.sortable? }
  end

  private
    # Ignoring capitals, read uncached: Fields::Shape checks inside its transaction.
    def name_unique_in_table
      return if name.blank? || table_id.nil?

      taken = self.class.uncached do
        self.class.where(table_id: table_id).where.not(id: id).where("lower(name) = lower(?)", name).exists?
      end
      errors.add(:base, "This table already has a field called #{name}") if taken
    end
end
