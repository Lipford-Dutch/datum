# A saved way of showing one table: a layout (View::Layouts: grid and form;
# board and calendar arrive in M7) with its own filters, sorts, grouping,
# hidden fields, field order and widths. A form keeps its settings in
# form_settings (View::Form) and, when its public link is on, the digest of
# the link's token. Everyone sees a view the same way; changing
# one goes through Views::Edit, which asks Access.
#
# Filters, sorts and grouping are in Rows::Query's shape and are checked by
# it when saved, so a view can only hold what the query can answer. The field
# lists are cosmetic: keys the table does not have are dropped, not refused.
# When a field is deleted or retyped, or a choice removed, fit_to_fields!
# drops the parts that no longer fit, so every view stays valid.
class View < ApplicationRecord
  include ActionText::Attachable # an embedded view in a page body (Embeds)

  LAYOUTS = View::Layouts.names.freeze
  DEFAULT_NAME = "All rows"
  NAME_MAXIMUM = 100
  WIDTHS = 60..800
  FROZEN = 1..10

  belongs_to :table, class_name: "Page"

  attribute :filters, :json, default: -> { [] }
  attribute :sorts, :json, default: -> { [] }
  attribute :group_by, :json
  attribute :hidden_fields, :json, default: -> { [] }
  attribute :field_order, :json, default: -> { [] }
  attribute :field_widths, :json, default: -> { {} }
  attribute :form_settings, :json, default: -> { {} }

  normalizes :name, with: -> { it.to_s.squish }

  validates :name, presence: { message: "is needed" }, length: { maximum: NAME_MAXIMUM }
  validates :layout, inclusion: { in: LAYOUTS, message: "is not a view layout" }
  validates :frozen_fields, inclusion: { in: FROZEN, message: "must be a whole number from #{FROZEN.min} to #{FROZEN.max}" }
  validate :query_fits_table
  validate :form_fits

  before_validation :tidy_field_lists

  scope :ordered, -> { order(:position, :id) }

  # The settings a member can change, as the grid sends them.
  SETTINGS = %w[name filters sorts group_by hidden_fields field_order field_widths frozen_fields].freeze

  # A form's settings, and the form that link opens if it is switched on.
  def form = View::Form.new(self)
  def form? = layout == "form"
  def public_link? = form_token_digest.present?

  def self.find_form(token)
    where(layout: "form").where.not(form_token_digest: nil).find_by(form_token_digest: Share.digest(token)) if token.present?
  end

  # In the editor an embed shows as a small card; shown, it is drawn live (EmbedsHelper).
  def to_attachable_partial_path = "embeds/card"
  def attachable_content_type = Embeds::CONTENT_TYPE
  def attachable_plain_text_representation(_caption = nil) = "[an embedded view]"

  def as_json(*)
    { id: id, name: name, layout: layout, position: position, filters: filters, sorts: sorts, group_by: group_by,
      hidden_fields: hidden_fields, field_order: field_order, field_widths: field_widths, frozen_fields: frozen_fields }
  end

  # Takes settings from a member. Most replace what was there; but widths
  # merge (a width of null removes it), hide, show and move_field change one
  # field each, and remove_sorts, add_sorts, remove_filters and add_filters
  # change one sort or filter each (removals first), so two members changing
  # different parts of one view both keep their change.
  #
  #   add_sorts:      [{ field, direction, before, first }] (before: the field
  #                   whose sort it goes ahead of; first: true puts it first;
  #                   neither: last). A field sorts once.
  #   remove_sorts:   [field keys]
  #   add_filters:    [{ field, op, value }] (one already there is not doubled)
  #   remove_filters: [{ field, op, value }] (each removes one that is the same)
  def apply(settings)
    settings = settings.to_h.stringify_keys
    @form_shape_problem = nil
    apply_sorts(settings.delete("remove_sorts"), settings.delete("add_sorts"))
    apply_filters(settings.delete("remove_filters"), settings.delete("add_filters"))
    widths = settings.delete("field_widths")
    self.field_widths = field_widths.merge(widths.stringify_keys).compact if widths.is_a?(Hash)
    hide = Array(settings.delete("hide")).map(&:to_s)
    show = Array(settings.delete("show")).map(&:to_s)
    self.hidden_fields = (hidden_fields - show + hide).uniq if hide.any? || show.any?
    if settings.key?("form") && form?
      begin
        self.form_settings = form.apply(settings.delete("form"))
      rescue View::Form::Invalid => invalid
        @form_shape_problem = invalid.message
      end
    end
    settings.delete("form")
    move = settings.delete("move_field")
    move_field(move["field"].to_s, before: move["before"].presence&.to_s) if move.is_a?(Hash)
    assign_attributes(settings.slice(*SETTINGS))
    self
  end

  # The settings to copy into a new view.
  def settings = as_json.slice(*SETTINGS.map(&:to_sym)).except(:name).stringify_keys

  # Drops every filter, sort or grouping the table's fields can no longer
  # answer, and field keys it no longer has. Saves when anything changed.
  def fit_to_fields!
    self.filters = Array(filters).select { fits?(filters: [ it ]) }
    self.sorts = Array(sorts).select { fits?(sorts: [ it ]) }
    self.group_by = nil if group_by.present? && !fits?(group_by: group_by)
    tidy_field_lists
    save! if changed?
  end

  private
    def apply_sorts(removed, added)
      return if removed.nil? && added.nil?

      list = Array(sorts).map { it.to_h.stringify_keys }
      gone = Array(removed).map(&:to_s) + Array(added).filter_map { it.is_a?(Hash) ? it.stringify_keys["field"].to_s : nil }
      list.reject! { it["field"].to_s.in?(gone) }
      Array(added).each do |sort|
        next list << sort unless sort.is_a?(Hash) # refused by the query check, with a sentence

        sort = sort.stringify_keys
        at = ActiveModel::Type::Boolean.new.cast(sort["first"]) ? 0 : list.index { it["field"].to_s == sort["before"].to_s } || list.size
        list.insert(at, sort.slice("field", "direction"))
      end
      self.sorts = list
    end

    def apply_filters(removed, added)
      return if removed.nil? && added.nil?

      same = ->(a, b) { a.is_a?(Hash) && b.is_a?(Hash) && JSON.generate(a.stringify_keys.slice("field", "op", "value")) == JSON.generate(b.stringify_keys.slice("field", "op", "value")) }
      list = Array(filters).dup
      Array(removed).each { |filter| (at = list.index { same.(it, filter) }) && list.delete_at(at) }
      Array(added).each { |filter| list << filter unless list.any? { same.(it, filter) } }
      self.filters = list
    end

    # field_order with key just before before (nil: last). The order covers
    # every field but the primary one, which always comes first.
    def move_field(key, before:)
      keys = table.fields.reject(&:primary?).map(&:key)
      return unless keys.include?(key)

      order = ((field_order & keys) + (keys - field_order)) - [ key ]
      order.insert(order.index(before) || order.size, key)
      self.field_order = order
    end

    def fits?(**query)
      Rows::Query.new(table, member: nil, **query).problems.empty?
    rescue StandardError
      false
    end

    def form_fits
      return unless form?

      errors.add(:base, @form_shape_problem) if @form_shape_problem
      form.problems.each { errors.add(:base, it) }
    end

    def query_fits_table
      return unless table&.table?

      Rows::Query.new(table, member: nil, filters: filters, sorts: sorts, group_by: group_by).problems.each { errors.add(:base, it) }
    end

    # Field lists keep only this table's keys, once each; the primary field is
    # never hidden (its cell opens the row). Widths are whole pixels in range.
    def tidy_field_lists
      keys = table ? table.fields.map(&:key) : []
      primary = table&.primary_field&.key
      self.hidden_fields = key_list(hidden_fields, keys) - [ primary ]
      self.field_order = key_list(field_order, keys)
      self.field_widths = field_widths.is_a?(Hash) ? field_widths.to_h { |key, width| [ key.to_s, width_of(width) ] }.slice(*keys).compact : {}
    end

    def key_list(given, keys) = Array(given).map(&:to_s).uniq & keys

    def width_of(given)
      Integer(given.to_s, 10).clamp(WIDTHS)
    rescue ArgumentError
      nil
    end
end
