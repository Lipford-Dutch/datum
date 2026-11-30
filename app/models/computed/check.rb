# The formula editor's check of formula text for one formula field (saved
# or not): the engine's refusal, with its position, or the result type; and
# what the formula gives for the first rows of the table. Reads only. A
# formula reading a field whose value the member may not see
# (Computed::Sources) is refused, and nothing is previewed.
class Computed::Check
  def initialize(table, field, text, access:)
    @table = table
    @field = field
    @text = text
    @sources = Computed::Sources.new(access)
  end

  # { ok:, result_type: } or { ok: false, error: { message, position } }.
  def result
    compiled
    return { ok: false, error: { message: hidden_sentence, position: nil } } if hidden_sentence

    { ok: true, result_type: compiled.result_type.to_s }
  rescue Formula::SyntaxError => error
    { ok: false, error: { message: error.message, position: error.position } }
  rescue Formula::LoopError => error
    { ok: false, error: { message: error.message, position: nil } }
  end

  # [{ title, value }] for the first rows: what each would show.
  def preview(count)
    formula = compiled
    return [] if hidden_sentence

    rows = @table.live_rows.order(:position, :id).limit(count).to_a
    fields = @table.fields.to_a.index_by(&:key)
    inputs = formula.dependencies.filter_map { fields[it] }
    titles = titles_for(rows, inputs)
    shown = Field.new(table: @table, key: @field.key || "new", name: @field.name, type: "formula",
      options: @field.options.merge("result_type" => formula.result_type.to_s)).value_type
    rows.map do |row|
      values = inputs.to_h { [ it.key, Computed::Values.input(it, row, titles: titles) ] }
      stored = Computed::Values.stored(formula.evaluate(values, now: Datum.now))
      { title: row.name, value: shown.format(stored), error: shown.error_message(stored) }.compact
    end
  rescue Formula::SyntaxError, Formula::LoopError
    []
  end

  private
    # "You cannot use Cust phone: …" for the first field read that the member may not see.
    def hidden_sentence
      return @hidden_sentence if defined?(@hidden_sentence)

      fields = @table.fields.to_a.index_by(&:key)
      hidden = compiled.dependencies.filter_map { fields[it] }.find { !@sources.allowed?(it) }
      @hidden_sentence = hidden && Computed::Sources.refusal("use", hidden)
    end

    def compiled
      @compiled ||= Computed::Formulas.compile_text(@text, @field, fields: @table.fields.to_a.reject { it.id == @field.id && @field.persisted? } + [ @field ].select(&:persisted?)).tap do |compiled|
        Computed::Graph.check!(@field, options: @field.options.merge("formula" => compiled.canonical))
      end
    end

    def titles_for(rows, inputs)
      keys = inputs.select(&:link?).map(&:key)
      ids = rows.flat_map { |row| keys.flat_map { Array(row.values[it]) } }.uniq
      ids.empty? ? {} : Page.rows.untrashed.where(id: ids).pluck(:id, :title).to_h
    end
end
