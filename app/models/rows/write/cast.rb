# Part of Rows::Write: submitted values to stored ones, through each field's
# type, with every problem as a sentence. Attachments are cast last, and only
# when everything else is fine, so a refused write uploads nothing.
#
# With expected (the stored values a form was rendered with), a field whose
# submitted value is what the form showed (the type's input of the expected
# value) is dropped before it is cast: the member did not change it, so it
# is never written, even when it would not read back exactly.
#
# partial: true (pasting) casts every value on its own: the refused ones are
# reported by key and the rest still go. Pasted text never holds a new file.
class Rows::Write::Cast
  # access: the writer's, for the types that ask it (a link names rows of a
  # table the member must be able to see). copy_of: a bulk copy's source
  # table (#96): a value may name its rows' files, and a stored member who is
  # no longer active is kept.
  def initialize(fields, row:, access: nil, copy_of: nil)
    @by_key = fields.index_by(&:key)
    @row = row
    @access = access
    @copy_of = copy_of
  end

  # [{ key => stored value }, problems, { key => problem }]
  def call(values, expected: nil, partial: false)
    values = {} if values.nil?
    return [ {}, [ "Values must be an object of field keys and values." ], {} ] unless values.is_a?(Hash)
    return [ {}, [ "Expected values must be an object of field keys and values." ], {} ] unless expected.nil? || expected.is_a?(Hash)

    values = values.transform_keys(&:to_s)
    values = values.reject { |key, raw| @by_key[key] && shown?(@by_key[key], raw, expected[key]) } if expected
    cast(values, partial: partial)
  end

  private
    def cast(values, partial:)
      refused = {}
      cast = {}
      files, others = values.partition { |key, _| @by_key[key]&.type == "attachment" }
      (others + files).each do |key, raw|
        field = @by_key[key]
        next if refused.any? && field&.type == "attachment" && !partial
        next refused[key] = "There is no field #{key.truncate(40)} in this table." unless field
        next refused[key] = "#{field.name} is #{field.computed? ? "worked out" : "set"} by datum and cannot be changed." if field.value_type.system?
        next refused[key] = "#{field.name} takes files, which cannot be pasted." if partial && field.type == "attachment" && !Array(raw).all? { it.is_a?(String) }

        type = field.value_type
        cast[key] =
          if type.class.takes_access? then type.cast(raw, row: @row, access: @access)
          elsif @copy_of && field.type == "attachment" then type.cast(raw, row: @row, from: @copy_of)
          elsif @copy_of && field.type == "person" then type.cast(raw, row: @row, copied: true)
          else type.cast(raw, row: @row)
          end
      rescue Field::Type::Invalid => invalid
        refused[key] = invalid.message
      end
      [ cast, refused.values, refused ]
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
