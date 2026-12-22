# A saved way of showing one table: a layout (View::Layouts: grid, form,
# board and calendar) with its own filters, sorts, grouping, hidden fields,
# field order and widths. A form keeps its settings in
# form_settings (View::Form) and, when its public link is on, the digest of
# the link's token. Everyone sees a view the same way; changing
# one goes through Views::Edit, which asks Access.
#
# Filters, sorts and grouping are in Rows::Query's shape (filters all hold,
# or a group { "any" => [...] } holds when one of its filters does) and are
# checked by it when saved, so a view can only hold what the query can answer. The field
# lists are cosmetic: keys the table does not have are dropped, not refused.
# When a field is deleted or retyped, or a choice removed, fit_to_fields!
# drops the parts that no longer fit, so every view stays valid.
#
# The layout is chosen when the view is created and never changes.
#
# A board (M7) groups its rows into columns by group_by, which must be a
# single select field; hidden_columns and collapsed_columns name its columns
# (choice ids, and NO_VALUE for the rows with none). A calendar places rows
# by date_field and spans them to end_date_field when it has one; both are
# date fields. Both show card_fields on each card or entry, after the title.
class View < ApplicationRecord
  include ActionText::Attachable # an embedded view in a page body (Embeds)

  LAYOUTS = View::Layouts.names.freeze
  NO_VALUE = "none" # the board's column of rows with no choice
  CARD_FIELDS = 6 # at most, on a card or calendar entry
  DEFAULT_NAME = "All rows"
  NAME_MAXIMUM = 100
  WIDTHS = 60..800
  FROZEN = 1..10
  ROW_HEIGHTS = %w[compact medium tall].freeze

  belongs_to :table, class_name: "Page"
  # #103: its public links (Share with this view), the live one and those
  # switched off; they go with the view (the foreign key cascades too).
  has_many :shares, dependent: :delete_all

  attribute :filters, :json, default: -> { [] }
  attribute :sorts, :json, default: -> { [] }
  attribute :group_by, :json
  attribute :hidden_fields, :json, default: -> { [] }
  attribute :field_order, :json, default: -> { [] }
  attribute :field_widths, :json, default: -> { {} }
  attribute :summaries, :json, default: -> { {} }
  attribute :form_settings, :json, default: -> { {} }
  attribute :card_fields, :json, default: -> { [] }
  attribute :hidden_columns, :json, default: -> { [] }
  attribute :collapsed_columns, :json, default: -> { [] }

  attr_readonly :layout

  normalizes :name, with: -> { it.to_s.squish }

  validates :name, presence: { message: "is needed" }, length: { maximum: NAME_MAXIMUM }
  validates :layout, inclusion: { in: LAYOUTS, message: "is not a view layout" }
  validates :frozen_fields, inclusion: { in: FROZEN, message: "must be a whole number from #{FROZEN.min} to #{FROZEN.max}" }
  validates :row_height, inclusion: { in: ROW_HEIGHTS, message: "must be compact, medium or tall" }
  validate :query_fits_table
  validate :form_fits
  validate :layout_fits_fields

  before_validation :tidy_field_lists

  scope :ordered, -> { order(:position, :id) }

  # The settings a member can change, as the grid sends them.
  SETTINGS = %w[
    name filters sorts group_by hidden_fields field_order field_widths summaries frozen_fields row_height
    card_fields hidden_columns collapsed_columns date_field end_date_field
  ].freeze

  # Settings that add or take out one item of a list, so two members
  # changing one list at once both keep their change: { op => list }.
  LIST_CHANGES = {
    "show_on_cards" => [ :card_fields, :add ], "hide_on_cards" => [ :card_fields, :remove ],
    "hide_columns" => [ :hidden_columns, :add ], "show_columns" => [ :hidden_columns, :remove ],
    "collapse_columns" => [ :collapsed_columns, :add ], "expand_columns" => [ :collapsed_columns, :remove ]
  }.freeze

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
      hidden_fields: hidden_fields, field_order: field_order, field_widths: field_widths, summaries: summaries, frozen_fields: frozen_fields,
      row_height: row_height, card_fields: card_fields, hidden_columns: hidden_columns, collapsed_columns: collapsed_columns,
      date_field: date_field, end_date_field: end_date_field }
  end

  # A calendar places rows by a date field, or by a formula that works out a
  # date (read only: its entries cannot be moved).
  def self.dated_by?(field)
    field.type == "date" || (field.type == "formula" && field.value_type.result_type.in?(%i[date datetime]))
  end

  def board? = layout == "board"
  def calendar? = layout == "calendar"

  # #103: the view's public link switched on now, if any (not a form's link,
  # which is form_token_digest).
  def live_link = shares.links.switched_on.first

  # The last public link made for this view, on or off; or nil.
  def newest_link = shares.view_links.order(:id).last

  # Why datum switched this view's newest link off itself (a field change
  # widened it), until a member dismisses it or makes a new link; or nil.
  def link_switched_off_reason
    link = newest_link
    link.switched_off_reason if link&.revoked_at
  end

  # The ids among views that have a live public link: one query for a row of tabs.
  def self.shared_ids(views) = Share.view_links.switched_on.where(view_id: views.map(&:id)).pluck(:view_id).to_set

  # The fields the view shows, left to right, the primary field first. A
  # grid: its order, then any field it does not name yet, less the hidden
  # ones. A board: its column's field, then the fields on its cards. A
  # calendar: its date fields, then the fields on its entries.
  def shown_fields
    all = table.fields.to_a
    by_key = all.index_by(&:key)
    shown =
      if board? then [ group_field, *card_fields.filter_map { by_key[it] } ]
      elsif calendar? then [ start_field, end_field, *card_fields.filter_map { by_key[it] } ]
      else (field_order.filter_map { by_key[it] } + all.reject { it.key.in?(field_order) }).reject { it.key.in?(hidden_fields) }
      end
    [ all.find(&:primary?), *shown.compact.reject(&:primary?) ].compact.uniq
  end

  # Why this view cannot be shared by a public link now, as a sentence; nil
  # when it can. sources: the link's maker's, as they are now
  # (Computed::Sources). A form has its own link. A board needs its field,
  # a calendar its date: they draw it. A field it draws by (its grouping,
  # columns or dates) may not name members, as no public link does; and
  # nothing it filters, sorts or draws by may come from a table the maker
  # may not see, so the link never shows more than its maker could; nor may
  # it be drawn, sorted or filtered by a field that reads other rows of its
  # own table, which could carry the rows its filter leaves out.
  def public_link_problem(sources)
    return "A form is shared by its own public link, in its settings." if form?
    return "This board has no field to make its columns from. Choose one first." if board? && group_field.nil?
    return "This calendar has no date field to place rows by. Choose one first." if calendar? && start_field.nil?

    drawn = (calendar? ? [ start_field, end_field ] : [ group_field ]).compact
    person = drawn.find { sources.names_members?(it) }
    return "It #{calendar? ? "places rows" : "groups rows"} by #{person.name}, which shows member names. A public link never does." if person

    sorted = sort_fields.find { sources.names_members?(it) }
    return "It sorts by #{sorted.name}, a person field. Public links never show or order by people." if sorted

    own = { (calendar? ? "places rows" : "groups") => drawn, "sorts" => sort_fields, "filters" => filter_fields }
    own.each do |verb, fields|
      reader = fields.find { sources.reads_own_rows?(it) }
      return "It #{verb} by #{reader.name}, which reads other rows of this table. A public link shows only the rows the view keeps." if reader
    end

    unseen = (drawn + condition_fields).find { !sources.allowed?(it) }
    "It uses #{unseen.name}, which shows data you do not have access to." if unseen
  end

  # What a public link to this view is made from, made for maker (whose
  # access decides the fields shown): kept on the link (Share#view_guard)
  # when it is made or a member saves the view, and compared on every
  # request and after every field change (link_guard_matches?).
  #   fields:  the keys of the fields the link shows; it never shows another.
  #   digest:  what its rows are chosen and placed by: layout, filters,
  #            sorts, grouping, a board's hidden columns, a calendar's dates,
  #            what each field it filters, groups or places rows by is
  #            worked out from (Computed::Sources#lineage; a sort cannot
  #            widen a link, so only its settings count), and the week's
  #            first day and the time zone when a relative date or a formula
  #            reading the clock decides its rows.
  #   shown:   for each computed or link field shown, a digest of which
  #            fields it is worked out from and how (not their places), so it
  #            cannot come to carry another field's values.
  #   choices: the choices, by id and name, of each select a deciding
  #            formula, lookup or rollup reads: a formula reads a choice by
  #            its name. Adding, recolouring or reordering one changes
  #            nothing; renaming or removing one does.
  #   tables:  the tables all of that was read from, so a field change
  #            checks only the links it can reach (Sharing.check_view_links).
  def link_guard(maker)
    keys = Computed::Sources.new(Access.new(maker)).public_fields(table, view: self).map(&:key)
    guard_for(keys).merge("fields" => keys)
  end

  # Whether this view still matches guard (a Share#view_guard): anything
  # but a hash made by link_guard does not. walker: a Computed::Sources to
  # walk definitions with, shared when many links are checked at once.
  def link_guard_matches?(guard, walker: nil)
    return false unless guard.is_a?(Hash) && guard["digest"].is_a?(String) && guard["fields"].is_a?(Array)

    now = guard_for(guard["fields"].map(&:to_s), walker)
    shown = guard["shown"].is_a?(Hash) ? guard["shown"] : {}
    choices = guard["choices"].is_a?(Hash) ? guard["choices"] : {}
    now["digest"] == guard["digest"] &&
      now["shown"].all? { |key, digest| shown[key] == digest } &&
      choices.all? { |id, named| named.is_a?(Hash) && named.all? { |choice, name| now["choices"].dig(id, choice) == name } }
  end

  # The fields that decide which rows a link shows and where: what it
  # filters by, and groups, stacks or places rows by.
  def deciding_fields = ((calendar? ? [ start_field, end_field ] : [ group_field ]).compact + filter_fields).uniq

  # The board's field (a single select), or nil while it has none.  # The board's field (a single select), or nil while it has none.
  def group_field = (table.fields.find { it.key == group_by["field"].to_s } if group_by.is_a?(Hash))

  def start_field = (table.fields.find { it.key == date_field } if date_field)

  def end_field = (table.fields.find { it.key == end_date_field } if end_date_field)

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
  #   add_filters:    [{ field, op, value } or { any: [...] }] (one already
  #                   there is not doubled)
  #   remove_filters: [the same] (each removes one that is the same)
  def apply(settings)
    settings = settings.to_h.stringify_keys
    @form_shape_problem = nil
    apply_sorts(settings.delete("remove_sorts"), settings.delete("add_sorts"))
    apply_filters(settings.delete("remove_filters"), settings.delete("add_filters"))
    widths = settings.delete("field_widths")
    self.field_widths = field_widths.merge(widths.stringify_keys).compact if widths.is_a?(Hash)
    given_summaries = settings.delete("summaries")
    self.summaries = summaries.merge(given_summaries.stringify_keys).compact if given_summaries.is_a?(Hash)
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
    LIST_CHANGES.each do |op, (list, how)|
      next unless settings.key?(op)

      items = Array(settings.delete(op)).map(&:to_s)
      current = Array(public_send(list)).map(&:to_s)
      public_send(:"#{list}=", how == :add ? (current + items).uniq : current - items)
    end
    assign_attributes(settings.slice(*SETTINGS))
    self
  end

  # The settings to copy into a new view.
  def settings = as_json.slice(*SETTINGS.map(&:to_sym)).except(:name).stringify_keys

  # Drops every filter, sort or grouping the table's fields can no longer
  # answer, and field keys it no longer has. Saves when anything changed.
  # Answers what of it a public link is drawn by changed, as phrases ("its
  # filter on Status no longer applies"), so its link can be switched off
  # (#103: a link fails closed); empty when nothing did. names: the names of
  # fields deleted just now, by key, for those phrases.
  def fit_to_fields!(names: {})
    before = link_parts
    self.filters = Array(filters).filter_map { fitting_filter(it) }
    self.sorts = Array(sorts).select { fits?(sorts: [ it ]) }
    self.group_by = nil if group_by.present? && !fits?(group_by: group_by)
    self.group_by = nil if board? && group_by.present? && group_field&.type != "single_select"
    self.date_field = nil unless date_field_fits?(date_field)
    self.end_date_field = nil unless date_field_fits?(end_date_field) && end_date_field != date_field
    tidy_field_lists
    save! if changed?
    link_breaks(before, names)
  end

  # A board's filters for its hidden columns: what keeps their rows out of
  # what it shows, as a link or an export reads it.
  def board_column_filters
    field = group_field if board?
    return [] unless field

    hidden = hidden_columns - [ NO_VALUE ]
    list = []
    list << { "field" => field.key, "op" => "is_none_of", "value" => hidden } if hidden.any?
    list << { "field" => field.key, "op" => "is_not_empty" } if hidden_columns.include?(NO_VALUE)
    list
  end

  private
    # What a public link is drawn by: which rows (filters, a board's hidden
    # columns), how they are grouped, and a calendar's dates.
    def link_parts
      { filters: Array(filters).deep_dup, group_by: group_by.deep_dup, hidden_columns: Array(hidden_columns).dup,
        date_field: date_field, end_date_field: end_date_field }
    end

    def link_breaks(before, names)
      name = ->(key) { table.fields.find { it.key == key.to_s }&.name || names[key.to_s] || "a deleted field" }
      keys = ->(list) { list.flat_map { it.is_a?(Hash) ? Array(it["any"] || it[:any] || [ it ]) : [] }.filter_map { it.is_a?(Hash) ? (it["field"] || it[:field]) : nil } }
      breaks = []
      gone = before[:filters] - Array(filters)
      breaks << "its filter on #{keys.(gone).map(&name).uniq.to_sentence} no longer applies" if gone.any?
      if before[:group_by] != group_by && before[:group_by].is_a?(Hash)
        grouped = name.(before[:group_by]["field"] || before[:group_by][:field])
        breaks << (board? ? "its columns by #{grouped} no longer apply" : "its grouping by #{grouped} no longer applies")
      end
      breaks << "a column it hid was removed" if (before[:hidden_columns] - Array(hidden_columns)).any?
      breaks << "its date field #{name.(before[:date_field])} no longer applies" if before[:date_field] && before[:date_field] != date_field
      breaks << "its end date field #{name.(before[:end_date_field])} no longer applies" if before[:end_date_field] && before[:end_date_field] != end_date_field
      breaks
    end

    # link_guard's parts but fields, for the shown keys given.
    def guard_for(keys, walker = nil)
      sources = walker || Computed::Sources.new(Access.new(nil)) # walks definitions only; reads no value
      walks = deciding_fields.flat_map { sources.walk(it) }
      deciding = walks.uniq { it.first.id }
      shown = table.fields.select { it.key.in?(keys) && (it.computed? || it.link?) }
      shown_walks = shown.to_h { [ it, sources.walk(it) ] }
      data = { "layout" => layout, "filters" => filters, "sorts" => sorts, "group_by" => group_by,
        "hidden_columns" => board? ? Array(hidden_columns).map(&:to_s).sort : [], "date_field" => date_field, "end_date_field" => end_date_field,
        "deciding" => deciding.map { sources.definition(it.first) }.sort_by { JSON.generate(it) }, "clock" => (clock if reads_clock?(deciding)) }
      walked = deciding.map(&:first) + shown_walks.values.flatten(1).map(&:first)
      { "digest" => digest(data),
        "shown" => shown_walks.to_h { |field, walk| [ field.key, digest(walk.map { sources.definition(it.first, reads_only: true) }) ] },
        "choices" => walks.select { |field, depth| depth.positive? && field.type.in?(%w[single_select multi_select]) }
          .to_h { |field, _| [ field.id.to_s, field.value_type.choices.to_h { [ it["id"], it["name"] ] } ] },
        "tables" => ([ table_id ] + walked.map(&:table_id) + walked.select(&:link?).map { it.options["table"] }).compact.uniq.sort }
    end

    # Whether a deciding filter is a relative date, or a deciding formula
    # reads the clock: then the week's first day and the zone decide rows.
    def reads_clock?(deciding)
      relative = Array(filters).flat_map { it.is_a?(Hash) ? Array(it["any"] || it[:any] || [ it ]) : [] }.any? { it.is_a?(Hash) && (it["op"] || it[:op]).to_s == "within" }
      relative || deciding.any? { |field, _| field.type == "formula" && field.options["formula"].to_s.match?(/\b(TODAY|NOW|WEEKDAY)\s*\(/i) }
    end

    def clock = { "week_start" => Workspace.pick(:week_start) || 0, "zone" => Datum.time_zone.tzinfo.name }

    def digest(data) = OpenSSL::Digest::SHA256.hexdigest(JSON.generate(sorted_keys(JSON.parse(JSON.generate(data)))))

    # Hashes with their keys in order, all the way down, so a fingerprint
    # does not depend on the order a setting was written in.
    def sorted_keys(value)
      case value
      when Hash then value.keys.sort.to_h { [ it, sorted_keys(value[it]) ] }
      when Array then value.map { sorted_keys(it) }
      else value
      end
    end

    # The fields the view filters by, groups of filters included.
    def filter_fields
      keys = Array(filters).flat_map { it.is_a?(Hash) ? Array(it["any"] || it[:any] || [ it ]) : [] }.filter_map { it.is_a?(Hash) ? (it["field"] || it[:field]).to_s : nil }
      table.fields.select { it.key.in?(keys) }
    end

    # The fields the view sorts by.
    def sort_fields
      keys = Array(sorts).filter_map { it.is_a?(Hash) ? (it["field"] || it[:field]).to_s : nil }
      keys.filter_map { |key| table.fields.find { it.key == key } }
    end

    # The fields the view's filters and sorts name.
    def condition_fields
      keys = Array(filters).flat_map { it.is_a?(Hash) ? Array(it["any"] || it[:any] || [ it ]) : [] }.filter_map { it.is_a?(Hash) ? (it["field"] || it[:field]).to_s : nil }
      keys += Array(sorts).filter_map { it.is_a?(Hash) ? (it["field"] || it[:field]).to_s : nil }
      table.fields.select { it.key.in?(keys) }
    end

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

      same = ->(a, b) { a.is_a?(Hash) && b.is_a?(Hash) && JSON.generate(filter_shape(a)) == JSON.generate(filter_shape(b)) }
      list = Array(filters).dup
      Array(removed).each { |filter| (at = list.index { same.(it, filter) }) && list.delete_at(at) }
      Array(added).each { |filter| list << filter unless list.any? { same.(it, filter) } }
      self.filters = list
    end

    # What makes two filters the same: a filter's field, operator and value,
    # or a group's filters (#77), in order.
    def filter_shape(filter)
      filter = filter.to_h.stringify_keys
      return filter.slice("field", "op", "value") unless filter.key?("any")

      { "any" => Array(filter["any"]).map { it.is_a?(Hash) ? filter_shape(it) : it } }
    end

    # The filter as far as it still fits the table: a group keeps the filters
    # in it that do, and goes when none does; nil when it no longer fits.
    def fitting_filter(filter)
      return (filter if fits?(filters: [ filter ])) unless filter.is_a?(Hash) && filter.stringify_keys.key?("any")

      kept = Array(filter.stringify_keys["any"]).select { fits?(filters: [ it ]) }
      { "any" => kept } if kept.any?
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

    # A board's field is a single select, a calendar's are date fields; nil
    # is allowed (a deleted field leaves the view asking for another).
    def layout_fits_fields
      return unless table&.table?

      if board? && group_by.present? && (field = group_field) && field.type != "single_select"
        errors.add(:base, "A board groups rows by a single select field, and #{field.name} is not one")
      end
      return unless calendar?

      [ date_field, end_date_field ].compact.each do |key|
        next if date_field_fits?(key)

        name = table.fields.find { it.key == key }&.name
        errors.add(:base, name ? "A calendar places rows by a date field or a formula that works out a date, and #{name} is neither" : "This table has no field #{key.truncate(40).inspect}")
      end
      errors.add(:base, "The end date must be another field than the date") if end_date_field.present? && end_date_field == date_field
    end

    def date_field_fits?(key) = key.nil? || table.fields.any? { it.key == key && View.dated_by?(it) }

    # Field lists keep only this table's keys, once each; the primary field is
    # never hidden (its cell opens the row). Widths are whole pixels in range.
    def tidy_field_lists
      fields_by_key = table ? table.fields.index_by(&:key) : {}
      keys = fields_by_key.keys
      primary = table&.primary_field&.key
      self.hidden_fields = key_list(hidden_fields, keys) - [ primary ]
      self.field_order = key_list(field_order, keys)
      self.field_widths = field_widths.is_a?(Hash) ? field_widths.to_h { |key, width| [ key.to_s, width_of(width) ] }.slice(*keys).compact : {}
      self.summaries = tidy_summaries(fields_by_key)
      self.card_fields = (key_list(card_fields, keys) - [ primary ]).first(CARD_FIELDS)
      self.date_field = date_field.presence&.to_s
      self.end_date_field = end_date_field.presence&.to_s
      columns = column_ids
      self.hidden_columns = key_list(hidden_columns, columns)
      self.collapsed_columns = key_list(collapsed_columns, columns)
    end

    # The board's columns: its field's choices and NO_VALUE.
    def column_ids
      return [] unless board? && table && group_by.is_a?(Hash)

      field = group_field
      field&.type == "single_select" ? field.value_type.choices.map { it["id"] } + [ NO_VALUE ] : []
    end

    def key_list(given, keys) = Array(given).map(&:to_s).uniq & keys

    def width_of(given)
      Integer(given.to_s, 10).clamp(WIDTHS)
    rescue ArgumentError
      nil
    end

    def tidy_summaries(fields_by_key)
      return {} unless summaries.is_a?(Hash)

      summaries.each_with_object({}) do |(key, fn), clean|
        field = fields_by_key[key.to_s]
        next unless field && fn.present? && Rows::Summary.valid_for?(field, fn)

        clean[field.key] = fn.to_s
      end
    end
end
