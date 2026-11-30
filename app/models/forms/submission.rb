# Sending a form: one new row in the form's table, through Rows::Write, so
# each value is cast and checked by its field's type and the row is logged.
# A member sends as themselves; a public form as the form
# (Rows::Write.new(nil, form: view)).
#
# Only the fields on the form are taken; anything else sent is ignored.
# The form's own checks come first: required fields, the size of what was
# typed, and on a public form its files (off unless the form allows them;
# then at most MAXIMUM_FILES, each at most MAXIMUM_FILE_BYTES, of SAFE_TYPES,
# as read from the file itself). Every problem is a sentence by field key,
# or on its own for the form as a whole; the caller shows them beside the
# fields with what was typed.
#
# A public form has a honeypot: an input people do not see. When it holds
# anything the submission is taken to be a robot's: nothing is written and
# the result looks like success, so the robot learns nothing.
class Forms::Submission
  MAXIMUM_TEXT_BYTES = 200.kilobytes
  MAXIMUM_FILES = 3
  MAXIMUM_FILE_BYTES = 10.megabytes
  SAFE_TYPES = %w[image/png image/jpeg image/gif image/webp application/pdf text/plain text/csv].freeze
  HONEYPOT = "leave_empty"
  MAXIMUM_REQUEST_BYTES = 1.megabyte # a whole request to send a form, files aside

  # The largest request sending view may be (Datum::PublicFormLimit): the
  # text, plus its files when it takes them. nil (no such form, or its link
  # off): the smallest, since nothing will be taken anyway.
  def self.request_limit(view)
    files = view&.form&.public_files?
    MAXIMUM_REQUEST_BYTES + (files ? MAXIMUM_FILES * MAXIMUM_FILE_BYTES : 0)
  end

  Result = Data.define(:row, :problems, :base) do
    def ok? = problems.empty? && base.empty?
  end

  attr_reader :view, :member

  # member: who sends it, or nil for the public form.
  def initialize(view, member:)
    @view = view
    @member = member
  end

  def public? = member.nil?

  def entries = @entries ||= view.form.entries(public: public?)

  # values: { field key => submitted value }; honeypot: the hidden input's text.
  def call(values, honeypot = nil)
    return Result.new(row: nil, problems: {}, base: []) if public? && honeypot.present?

    values = values.is_a?(Hash) ? values.stringify_keys.slice(*entries.map(&:key)) : {}
    values = only_new_files(values) if public?
    problems = checks(values)
    return Result.new(row: nil, problems: problems, base: []) if problems.any?
    return Result.new(row: nil, problems: {}, base: [ "This form is too long to send. Shorten what you wrote." ]) if too_long?(values)

    result = writer.create(view.table, values)
    return Result.new(row: result.row, problems: {}, base: []) if result.ok?

    Result.new(row: nil, problems: result.refused, base: result.refused.empty? ? result.problems : [])
  end

  private
    def writer = public? ? Rows::Write.new(nil, form: view) : Rows::Write.new(member)

    def checks(values)
      entries.each_with_object({}) do |entry, problems|
        raw = values[entry.key]
        if entry.required && blank?(raw, entry.field)
          problems[entry.key] = "#{entry.label} is needed."
        elsif public? && entry.field.type == "attachment"
          problem = files_problem(entry, uploads(raw))
          problems[entry.key] = problem if problem
        end
      end
    end

    def blank?(raw, field)
      case raw
      when nil then true
      when String then raw.strip.empty? || (field.type == "checkbox" && !ActiveModel::Type::Boolean.new.cast(raw.strip))
      when Array then raw.all? { it.is_a?(String) && it.strip.empty? }
      when Hash then blank?(raw.values, field)
      else false
      end
    end

    # A public form takes new files only, never a reference to a stored one.
    def only_new_files(values)
      values.to_h do |key, raw|
        field = entries.find { it.key == key }.field
        field.type == "attachment" ? [ key, uploads(raw) ] : [ key, raw ]
      end
    end

    def uploads(raw)
      raw = raw.values if raw.is_a?(Hash)
      Array(raw).select { it.respond_to?(:original_filename) && it.respond_to?(:tempfile) }
    end

    def files_problem(entry, files)
      return if files.empty?
      return "#{entry.label} takes at most #{MAXIMUM_FILES} files." if files.size > MAXIMUM_FILES

      files.each do |file|
        return "#{file.original_filename.to_s.truncate(60)} is larger than #{ActiveSupport::NumberHelper.number_to_human_size(MAXIMUM_FILE_BYTES)}." if file.size > MAXIMUM_FILE_BYTES
        return "#{file.original_filename.to_s.truncate(60)} is not a file this form takes: send an image, a PDF or a text file." unless SAFE_TYPES.include?(type_of(file))
      end
      nil
    end

    # The type read from the file's own bytes (and its name only for plain
    # text, which has no signature), never the type the browser claimed.
    def type_of(file)
      io = file.tempfile
      io.rewind
      Marcel::MimeType.for(io, name: file.original_filename.to_s)
    ensure
      io&.rewind
    end

    def too_long?(values)
      values.values.flatten.sum { it.is_a?(String) ? it.bytesize : 0 } > MAXIMUM_TEXT_BYTES
    end
end
