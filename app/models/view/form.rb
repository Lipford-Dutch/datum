# A form view's settings, kept as JSON in views.form_settings: its title,
# an introduction and the message shown after sending (plain text), which
# fields appear and in what order, each with a label and help text of its
# own and whether it is required, and whether a public form takes files.
#
# Until a member changes the field list, every field a form can take
# appears, in the table's order. Fields set by datum (system fields, and
# M6's computed fields) never appear. A public form takes only the types in
# PUBLIC_TYPES, which offer nothing about the workspace: never a person
# (that would list the members) or a link (that would list another table's
# rows), and files only when the form's settings allow them.
class View::Form
  TITLE_MAXIMUM = 200
  TEXT_MAXIMUM = 2_000 # the introduction, the message and each help text
  LABEL_MAXIMUM = 200

  PUBLIC_TYPES = %w[text long_text number currency percent checkbox date single_select multi_select url email phone attachment].freeze

  DEFAULT_MESSAGE = "Thank you. Your answers have been sent."

  # A change of the wrong shape (a list where text goes, a word where true
  # or false goes): refused whole with a sentence, nothing stored.
  class Invalid < StandardError; end

  BOOLEANS = [ true, false, "true", "false", "1", "0" ].freeze

  # A field as this form shows it.
  Entry = Data.define(:field, :label, :help, :required) do
    def key = field.key
  end

  attr_reader :view

  def initialize(view)
    @view = view
  end

  def settings = view.form_settings.is_a?(Hash) ? view.form_settings : {}

  # The title falls back to the view's name, never the table's, so a public
  # form says only what its settings say.
  def title = settings["title"].presence || view.name
  def intro = settings["intro"].to_s
  def message = settings["message"].presence || DEFAULT_MESSAGE
  def public_files? = settings["public_files"] == true

  # The fields this form shows, in order. public: true leaves out what a
  # public form may not offer.
  def entries(public: false)
    by_key = takeable.index_by(&:key)
    listed = settings["fields"].is_a?(Array) ? settings["fields"] : takeable.map { { "key" => it.key } }
    listed.filter_map do |entry|
      field = by_key[entry["key"].to_s] or next
      next if public && !public_type?(field)

      Entry.new(field: field, label: entry["label"].presence || field.name, help: entry["help"].to_s,
        required: entry["required"] == true)
    end
  end

  # The fields the form could show that it does not, in table order.
  def unlisted = takeable - entries.map(&:field)

  # Whether the field may be on a public form.
  def public_type?(field)
    field.type.in?(PUBLIC_TYPES) && (field.type != "attachment" || public_files?)
  end

  # The settings after a change, merged as View#apply does: the texts and
  # public_files replace what was there; field: { key, shown, label, help,
  # required } changes one field's entry (shown: false takes it off, true
  # puts it back at the end); move: { field, direction: up | down } moves
  # one entry. So two members changing different fields both keep theirs.
  # Raises Invalid when a change has the wrong shape.
  def apply(changes)
    changes = check_shape(changes)
    result = settings.deep_dup
    %w[title intro message].each { |name| result[name] = changes[name].to_s.strip if changes.key?(name) }
    result["public_files"] = ActiveModel::Type::Boolean.new.cast(changes["public_files"]) == true if changes.key?("public_files")
    list = entries.map { { "key" => it.key, "label" => (it.label if it.label != it.field.name), "help" => it.help.presence, "required" => it.required }.compact }
    change_entry(list, changes["field"].to_h.stringify_keys) if changes["field"].is_a?(Hash)
    move_entry(list, changes["move"].to_h.stringify_keys) if changes["move"].is_a?(Hash)
    result["fields"] = list if changes.key?("field") || changes.key?("move")
    result
  end

  # Sentences for settings that are too long; nothing is cut silently.
  def problems
    found = []
    found << "The title is longer than #{TITLE_MAXIMUM} characters." if settings["title"].to_s.length > TITLE_MAXIMUM
    found << "The introduction is longer than #{TEXT_MAXIMUM} characters." if settings["intro"].to_s.length > TEXT_MAXIMUM
    found << "The message after sending is longer than #{TEXT_MAXIMUM} characters." if settings["message"].to_s.length > TEXT_MAXIMUM
    Array(settings["fields"]).each do |entry|
      next unless entry.is_a?(Hash)

      found << "A label is longer than #{LABEL_MAXIMUM} characters." if entry["label"].to_s.length > LABEL_MAXIMUM
      found << "A help text is longer than #{TEXT_MAXIMUM} characters." if entry["help"].to_s.length > TEXT_MAXIMUM
    end
    found.uniq
  end

  private
    def check_shape(changes)
      raise Invalid, "The form's settings must be names and values." unless changes.is_a?(Hash)

      changes = changes.to_h.stringify_keys
      { "title" => "The title", "intro" => "The introduction", "message" => "The message after sending" }.each do |name, label|
        text!(changes, name, label)
      end
      boolean!(changes, "public_files", "Whether the public form takes files")
      if changes.key?("field")
        field = hash!(changes["field"], "A field's settings")
        raise Invalid, "A field's settings must name the field." unless field["key"].is_a?(String)

        text!(field, "label", "A label")
        text!(field, "help", "A help text")
        boolean!(field, "required", "Whether a field is required")
        boolean!(field, "shown", "Whether a field is on the form")
      end
      if changes.key?("move")
        move = hash!(changes["move"], "A move")
        raise Invalid, "A move must name a field and go up or down." unless move["field"].is_a?(String) && move["direction"].in?(%w[up down])
      end
      changes
    end

    def text!(hash, name, label)
      raise Invalid, "#{label} must be text." if hash.key?(name) && !(hash[name].nil? || hash[name].is_a?(String))
    end

    def boolean!(hash, name, label)
      raise Invalid, "#{label} must be true or false." if hash.key?(name) && !BOOLEANS.include?(hash[name])
    end

    def hash!(value, label)
      raise Invalid, "#{label} must be names and values." unless value.is_a?(Hash)

      value.to_h.stringify_keys
    end

    # Every field a member could fill in: not set by datum, not computed.
    def takeable
      view.table.fields.reject { it.value_type.system? || it.value_type.try(:computed?) }
    end

    def change_entry(list, change)
      key = change["key"].to_s
      return unless takeable.any? { it.key == key }

      at = list.index { it["key"] == key }
      if change.key?("shown") && !ActiveModel::Type::Boolean.new.cast(change["shown"])
        list.delete_at(at) if at
        return
      end
      entry = at ? list[at] : { "key" => key }.tap { list << it }
      entry["label"] = change["label"].to_s.strip if change.key?("label")
      entry["help"] = change["help"].to_s.strip if change.key?("help")
      entry["required"] = ActiveModel::Type::Boolean.new.cast(change["required"]) == true if change.key?("required")
      entry.delete("label") if entry["label"].blank?
      entry.delete("help") if entry["help"].blank?
    end

    def move_entry(list, move)
      at = list.index { it["key"] == move["field"].to_s } or return
      to = move["direction"] == "up" ? at - 1 : at + 1
      return unless to.between?(0, list.size - 1)

      list.insert(to, list.delete_at(at))
    end
end
