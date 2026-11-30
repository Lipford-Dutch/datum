# Compiling formula fields against their table's fields. A saved formula is
# stored with field keys in its braces (canonical); it is compiled from its
# display text (the current names), so the engine's sentences name fields as
# they are called now. Field names are unique in a table ignoring capitals,
# so the display text always resolves back to the same fields.
#
# Compiled formulas are kept per process, keyed by the formula and the
# fields it can see, so a write does not compile the table's formulas again.
module Computed::Formulas
  CACHE_SIZE = 1_000
  # The id a formula field not yet saved has in its own formula.
  UNSAVED = "new"

  @cache = {}
  @lock = Mutex.new

  class << self
    # The compiled formula of a saved formula field (current: its options, or
    # the ones it is about to have). Raises Formula::SyntaxError, as when a
    # field it reads was deleted.
    def compile(field, fields: table_fields(field), current: field.options)
      canonical = current["formula"].to_s
      seen = engine_fields(field, fields)
      cached([ canonical, seen ]) { Formula.compile(Formula.display(canonical, fields: seen), fields: seen) }
    end

    # Formula text as a member wrote it (with names), for field.
    def compile_text(text, field, fields: table_fields(field))
      Formula.compile(text, fields: engine_fields(field, fields))
    end

    # Whether a formula reads the time: TODAY() or NOW(). Such a formula is
    # worked out again once a day (RecalculateTodayJob).
    def volatile?(canonical)
      tokens = Formula::Lexer.tokenize(Formula::Lexer.readable(canonical.to_s))
      tokens.each_cons(2).any? { |name, after| name.type == :name && name.value.upcase.in?(%w[TODAY NOW]) && after.type == :lparen }
    rescue Formula::SyntaxError
      false
    end

    # The field keys named in stored (canonical) formula text.
    def keys_in(canonical)
      Formula::Lexer.tokenize(Formula::Lexer.readable(canonical.to_s)).select { it.type == :field }.map(&:value).uniq
    rescue Formula::SyntaxError
      []
    end

    private
      def table_fields(field) = field.table ? field.table.fields.to_a : []

      # The table's fields, and the field itself when it is not saved yet
      # (so a formula naming its own field is caught as a loop).
      def engine_fields(field, fields)
        seen = Computed::Values.formula_fields(fields.select(&:key))
        field.key.nil? && field.name.present? ? seen + [ Formula::Field.new(id: UNSAVED, name: field.name, type: :any) ] : seen
      end

      def cached(key)
        @lock.synchronize do
          return @cache[key] if @cache.key?(key)
        end
        compiled = yield
        @lock.synchronize do
          @cache.clear if @cache.size >= CACHE_SIZE
          @cache[key] = compiled
        end
      end
  end
end
