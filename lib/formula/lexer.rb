require "strscan"

module Formula
  # Splits formula text into tokens. Inside text, \" is a quote and \\ a
  # backslash; inside a field name, \{ \} and \\ stand for { } and \. Any other
  # backslash is kept as it is.
  class Lexer
    NUMBER = /\d+(?:\.\d+)?|\.\d+/
    NAME = /[A-Za-z_][A-Za-z0-9_]*/
    OPERATOR = /<>|==|<=|>=|!=|[=<>+\-*\/&]/
    SPACE = /[[:space:]]+/
    PUNCTUATION = { "(" => :lparen, ")" => :rparen, "," => :comma }.freeze

    def self.tokenize(text)
      new(text).tokenize
    end

    # Formula text as valid UTF-8, or a SyntaxError at the first character
    # that cannot be read.
    def self.readable(text)
      text = text.to_s
      text = text.encoding == Encoding::BINARY ? text.dup.force_encoding(Encoding::UTF_8) : text.encode(Encoding::UTF_8)
      return text if text.valid_encoding?
      position = text.each_char.find_index { |char| !char.valid_encoding? } + 1
      raise SyntaxError.new("There is a character at position #{position} that cannot be read. " \
        "Type it again, or paste the formula as plain text.", position:)
    rescue EncodingError
      raise SyntaxError.new("The formula has characters that cannot be read. Paste it as plain text.", position: 1)
    end

    def initialize(text)
      @text = text
      @scanner = StringScanner.new(text)
    end

    def tokenize
      tokens = []
      loop do
        @scanner.skip(SPACE)
        break if @scanner.eos?
        tokens << next_token
      end
      tokens << Token.new(:eof, nil, @text.length, @text.length)
    end

    private
      def next_token
        start = @scanner.charpos
        if (number = @scanner.scan(NUMBER))
          token(:number, BigDecimal(number), start)
        elsif (name = @scanner.scan(NAME))
          token(:name, name, start)
        elsif @scanner.skip("\"")
          token(:text, read_text(start), start)
        elsif @scanner.skip("{")
          token(:field, read_field(start), start)
        elsif (operator = @scanner.scan(OPERATOR))
          token(:op, check_operator(operator, start), start)
        elsif (type = PUNCTUATION[@scanner.peek(1)])
          token(type, @scanner.getch, start)
        else
          unknown(@scanner.getch, start)
        end
      end

      def token(type, value, start)
        Token.new(type, value, start, @scanner.charpos)
      end

      def read_text(start)
        text = +""
        loop do
          if (chunk = @scanner.scan(/[^"\\]+/))
            text << chunk
          elsif @scanner.skip("\"")
            return text
          elsif @scanner.scan(/\\(["\\])/)
            text << @scanner[1]
          elsif @scanner.skip("\\")
            text << "\\"
          else
            fail_at(start, "The text that starts at position #{start + 1} has no closing \". Put a \" at the end of the text.")
          end
        end
      end

      def read_field(start)
        name = +""
        loop do
          if (chunk = @scanner.scan(/[^{}\\\n]+/))
            name << chunk
          elsif @scanner.skip("}")
            return checked_name(name, start)
          elsif @scanner.scan(/\\([{}\\])/)
            name << @scanner[1]
          elsif @scanner.skip("\\")
            name << "\\"
          else
            fail_at(start, "The field name that starts at position #{start + 1} has no closing }. Put a } after the name.")
          end
        end
      end

      def checked_name(name, start)
        return name unless name.strip.empty?
        fail_at(start, "There is an empty {} at position #{start + 1}. Put a field name between the braces.")
      end

      def check_operator(operator, start)
        case operator
        when "<>" then fail_at(start, "There is a <> at position #{start + 1}. Use != for \"not equal to\".")
        when "==" then fail_at(start, "There is a == at position #{start + 1}. Use a single = to compare.")
        else operator
        end
      end

      def unknown(char, start)
        hint =
          case char
          when "“", "”" then " Use straight double quotes (\") around text."
          when "'" then " Put text in double quotes (\")."
          when "[" then " Put field names in braces, like {Price}."
          else ""
          end
        fail_at(start, "There is a #{char} at position #{start + 1} that a formula cannot use.#{hint}")
      end

      def fail_at(start, message)
        raise SyntaxError.new(message, position: start + 1)
      end
  end
end
