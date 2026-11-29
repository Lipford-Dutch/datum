# Part of Rows::Write: submitted values to stored ones, through each field's
# type, with every problem as a sentence. Attachments are cast last, and only
# when everything else is fine, so a refused write uploads nothing.
#
# With expected (the stored values a form was rendered with), a field whose
# submitted value is what the form showed (the type's input of the expected
# value) is dropped before it is cast: the member did not change it, so it
# is never written, even when it would not read back exactly.
class Rows::Write::Cast
  def initialize(fields, row:)
    @by_key = fields.index_by(&:key)
    @row = row
  end

  # [{ key => stored value }, problems]
  def call(values, expected: nil)
    values = {} if values.nil?
    return [ {}, [ "Values must be an object of field keys and values." ] ] unless values.is_a?(Hash)
    return [ {}, [ "Expected values must be an object of field keys and values." ] ] unless expected.nil? || expected.is_a?(Hash)

    values = values.transform_keys(&:to_s)
    values = values.reject { |key, raw| @by_key[key] && shown?(@by_key[key], raw, expected[key]) } if expected
    cast(values)
  end

  private
    def cast(values)
      problems = []
      cast = {}
      files, others = values.partition { |key, _| @by_key[key]&.type == "attachment" }
      (others + files).each do |key, raw|
        field = @by_key[key]
        next if problems.any? && field&.type == "attachment"
        next problems << "There is no field #{key.truncate(40)} in this table." unless field
        next problems << "#{field.name} is set by datum and cannot be changed." if field.value_type.system?

        cast[key] = field.value_type.cast(raw, row: @row)
      rescue Field::Type::Invalid => invalid
        problems << invalid.message
      end
      [ cast, problems ]
    end

    def shown?(field, raw, stored)
      !field.value_type.system? && comparable(raw) == comparable(field.value_type.input(stored))
    end

    # Submitted and shown values, compared as a form sends them: text with
    # its line endings and outer spaces evened out, lists without their blank
    # placeholder and in any order. A new file is never what was shown.
    def comparable(value)
      case value
      when nil then ""
      when String then value.gsub("\r\n", "\n").strip
      when Array then value.map { comparable(it) }.reject { it == "" }.sort_by(&:to_s)
      else value.respond_to?(:original_filename) ? Object.new : value.to_s
      end
    end
end
