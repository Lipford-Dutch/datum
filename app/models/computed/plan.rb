# One table's computed fields, worked out once per write: its link fields,
# its lookups and rollups (by what they read), its formulas compiled and in
# the order to work them out, and which of them read the time.
#
# A formula that no longer compiles (a field it reads was deleted) is still a
# node of the graph, whose value is its error (Broken): what reads it comes
# after it and is worked out to an error naming it, and is worked out again
# once the formula is fixed.
class Computed::Plan
  # A formula that cannot be worked out: it reads what its stored text still
  # names, and gives its error.
  Broken = Data.define(:dependencies, :error) do
    def evaluate(_values, now: nil) = Computed::Values.error(error)

    def field_name(_id) = nil

    def result_type = :any
  end

  attr_reader :table, :fields, :links, :throughs, :formulas

  def initialize(table, fields = table.fields.to_a)
    @table = table
    @fields = fields
    @by_key = fields.index_by(&:key)
    @links = fields.select(&:link?)
    @throughs = fields.select { it.type.in?(%w[lookup rollup]) }
    @formulas = {}
    fields.select { it.type == "formula" }.each { compile(it) }
    @graph = graph
  end

  def field(key) = @by_key[key]

  # A link field's partner, with its table, read once for every link here.
  def partner(link)
    @partners ||= Field.includes(:table).where(id: @links.map { it.options["partner"] }.compact).index_by(&:id)
    @partners[link.options["partner"]]
  end

  def computed? = @throughs.any? || @formulas.any?

  # Every computed field (lookups, rollups, formulas) by key: what "all" means.
  def computed_keys = @throughs.map(&:key) + @formulas.keys

  # The formulas that cannot be worked out, by key.
  def broken = @formulas.select { |_, formula| formula.is_a?(Broken) }

  # The lookups and rollups to work out again when dirty (keys) changed: each
  # one named, and each reading through a link named.
  def throughs_for(dirty)
    return @throughs if dirty == :all

    @throughs.select { dirty.include?(it.key) || dirty.include?(it.options["link"]) }
  end

  # The formulas to work out again, in order, when dirty changed; with
  # volatile, also those that read the time (and what reads them).
  def formulas_for(dirty, volatile: false)
    keys = dirty == :all ? @formulas.keys : dirty.to_a
    keys += volatile_keys if volatile
    @graph.affected_by(keys)
  end

  def volatile_keys
    @volatile_keys ||= @formulas.reject { |_, formula| formula.is_a?(Broken) }
      .select { |key, _| Computed::Formulas.volatile?(field(key).options["formula"]) }.keys
  end

  # The fields every formula reads, by key.
  def formula_inputs = @formula_inputs ||= @formulas.values.flat_map(&:dependencies).uniq.filter_map { field(it) }

  # The tables a field's values come from besides this one (through links,
  # and for a formula, through what it reads on this table): who may see
  # them decides who sees the value.
  def foreign_tables(key, seen = Set.new)
    return [] if seen.include?(key)

    seen << key
    field = field(key)
    case field&.type
    when "link" then [ field.options["table"] ].compact
    when "lookup", "rollup" then shown_from(field, seen)
    when "formula" then (@formulas[key]&.dependencies || []).flat_map { foreign_tables(it, seen) }.uniq
    else []
    end
  end

  def foreign?(key) = foreign_tables(key).any? { it != table.id }

  private
    # Loops are refused when saved; one here means stored options were
    # changed by hand, so its formulas show the loop's sentence instead.
    def graph
      Formula::Graph.new(@formulas)
    rescue Formula::LoopError => error
      error.fields.each { @formulas[it] = Broken.new(dependencies: [], error: broken_value(error.message)) }
      retry
    end

    def compile(field)
      sentence = field.value_type.broken
      @formulas[field.key] = sentence ? broken(field, sentence) : Computed::Formulas.compile(field, fields: @fields)
    rescue Formula::SyntaxError => error
      @formulas[field.key] = broken(field, error.message)
    end

    # The keys still named in a broken formula's stored text are what it reads.
    def broken(field, sentence)
      Broken.new(dependencies: Computed::Formulas.keys_in(field.options["formula"]) & @by_key.keys, error: broken_value(sentence))
    end

    def broken_value(sentence) = { "error" => sentence, "kind" => "formula", "root" => sentence }

    def link_target(key) = field(key)&.options&.dig("table")

    # A lookup or rollup shows a field of its link's table. Through a link
    # to this same table that field is one of ours, and may itself come from
    # another table (a formula of a lookup): its tables count too, as
    # Computed::Sources counts them when the value is read.
    def shown_from(field, seen)
      target = link_target(field.options["link"])
      return [] unless target
      return [ target ] unless target == table.id

      [ target ] + foreign_tables(field.options["field"], seen)
    end
end
