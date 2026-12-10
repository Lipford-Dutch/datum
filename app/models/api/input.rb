# Reading an API request's input (a JSON body or the query string, as a
# plain hash with string keys) by the shape each value must have. A value
# of the wrong shape is refused with a sentence naming it (422), never let
# through to fail later.
class Api::Input
  attr_reader :hash

  def initialize(hash)
    raise Api::Error.invalid([ "The body must be a JSON object." ]) unless hash.is_a?(Hash)

    @hash = hash.stringify_keys
  end

  def key?(name) = hash.key?(name.to_s)

  def [](name) = hash[name.to_s]

  # Text, at most maximum characters; nil when absent and not required.
  def string(name, required: false, maximum: nil)
    value = hash[name.to_s]
    return missing(name) if value.nil? && required
    return nil if value.nil?
    raise Api::Error.invalid([ { "message" => "#{name} must be text.", "field" => name.to_s } ]) unless value.is_a?(String)
    if maximum && value.length > maximum
      raise Api::Error.invalid([ { "message" => "#{name} is longer than #{maximum} characters.", "field" => name.to_s } ])
    end

    value
  end

  # A whole number (a JSON number, or digits as text from a query string).
  def integer(name, required: false, range: nil)
    value = hash[name.to_s]
    return missing(name) if value.nil? && required
    return nil if value.nil? || value == ""

    number = value.is_a?(Integer) ? value : (Integer(value, 10) if value.is_a?(String) && value.match?(/\A-?\d{1,18}\z/))
    unless number && (range.nil? || range.cover?(number))
      bounds = range ? " from #{range.min} to #{range.max}" : ""
      raise Api::Error.invalid([ { "message" => "#{name} must be a whole number#{bounds}.", "field" => name.to_s } ])
    end

    number
  end

  def boolean(name, required: false)
    value = hash[name.to_s]
    return missing(name) if value.nil? && required
    return nil if value.nil?
    return value if value == true || value == false
    return value == "true" if value.in?(%w[true false])

    raise Api::Error.invalid([ { "message" => "#{name} must be true or false.", "field" => name.to_s } ])
  end

  def object(name, required: false)
    value = hash[name.to_s]
    return missing(name) if value.nil? && required
    return nil if value.nil?
    raise Api::Error.invalid([ { "message" => "#{name} must be an object.", "field" => name.to_s } ]) unless value.is_a?(Hash)

    value
  end

  def list(name, required: false)
    value = hash[name.to_s]
    return missing(name) if value.nil? && required
    return nil if value.nil?
    raise Api::Error.invalid([ { "message" => "#{name} must be a list.", "field" => name.to_s } ]) unless value.is_a?(Array)

    value
  end

  # Only these names may be sent; anything else is refused, so a misspelt
  # name is never silently ignored.
  def only!(*names)
    unknown = hash.keys - names.flatten.map(&:to_s)
    return self if unknown.empty?

    raise Api::Error.invalid(unknown.first(5).map { { "message" => "#{it.truncate(40)} is not something this request takes. It takes: #{names.flatten.join(", ")}.", "field" => it.truncate(40) } })
  end

  private
    def missing(name)
      raise Api::Error.invalid([ { "message" => "#{name} is needed.", "field" => name.to_s } ])
    end
end
