module Formula
  # Stored formula text keeps field ids in the braces instead of names, so
  # renaming a field never breaks a formula. Everything else is kept as written.
  module Canonical
    # What a field that no longer exists shows as.
    DELETED = "deleted field"

    # The text with each field reference replaced by its field's id.
    # `fields_at` maps a field token's position to its Field.
    def self.write(text, tokens, fields_at)
      replace(text, tokens) { |token| fields_at.fetch(token.position).id.to_s }
    end

    def self.display(canonical, fields)
      text = Lexer.readable(canonical)
      by_id = fields.to_h { |field| [ field.id.to_s, field ] }
      replace(text, Lexer.tokenize(text)) { |token| by_id[token.value]&.name&.to_s || DELETED }
    end

    def self.replace(text, tokens)
      result = +""
      last = 0
      tokens.each do |token|
        next unless token.type == :field
        result << text[last...token.start] << "{" << escape(yield(token)) << "}"
        last = token.stop
      end
      result << text[last..]
    end

    def self.escape(name)
      name.gsub(/[{}\\]/) { |char| "\\#{char}" }
    end
  end
end
