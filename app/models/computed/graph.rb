# What depends on what among the computed fields of the whole workspace, to
# refuse a change that would close a loop: a formula reading itself, two
# formulas reading each other, or a formula reading a rollup that reads a
# formula on another table that reads a lookup of the first (lookups and
# rollups read the linked table's field). Field keys are unique across
# tables, so they name the nodes. Formula::Graph finds the loop and words it.
class Computed::Graph
  # A computed field as Formula::Graph sees one: what it reads, and the
  # names of every field to word a loop with.
  Node = Data.define(:dependencies, :names) do
    def field_name(id) = names[id]
  end

  # Raises Formula::LoopError when field, with options (its new ones, or its
  # own), would read itself through other computed fields.
  def self.check!(field, options: field.options)
    new(field, options).check!
  end

  def initialize(field, options)
    @field = field
    @options = options
  end

  def check!
    nodes = others.to_h { [ it.key, node(it, it.options) ] }
    nodes[id] = node(@field, @options)
    Formula::Graph.new(nodes)
  end

  private
    def id = @field.key || Computed::Formulas::UNSAVED

    def others
      Field.where(type: Field::COMPUTED).where.not(id: @field.id).to_a
    end

    def node(field, options)
      Node.new(dependencies: dependencies(field, options), names: names)
    end

    def dependencies(field, options)
      case field.type
      when "formula" then field_reads(field, options)
      else [ options["link"], options["field"] ].compact
      end
    end

    def field_reads(field, options)
      Computed::Formulas.compile(field, fields: fields_of(field.table_id), current: options).dependencies
    rescue Formula::SyntaxError
      []
    end

    def fields_of(table_id)
      @fields_of ||= {}
      # A field not saved yet is in its own formula as Computed::Formulas::UNSAVED.
      @fields_of[table_id] ||= Field.where(table_id: table_id).ordered.to_a.map { it.id == @field.id ? @field : it }
    end

    # Every field's name, with its table's when it is not on this field's table.
    def names
      @names ||= begin
        tables = Page.where(id: Field.distinct.select(:table_id)).pluck(:id, :title).to_h
        found = Field.pluck(:key, :name, :table_id).to_h do |key, name, table_id|
          [ key, table_id == @field.table_id ? name : "#{name} (in #{tables[table_id].presence || "Untitled"})" ]
        end
        found[id] = @field.name
        found
      end
    end
end
