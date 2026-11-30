require "test_helper"

# The oracle: a chain of three tables, Customers <- Jobs <- Materials, put
# through a script of the changes a member makes, and after each change every
# computed value compared with a plain-Ruby recomputation from the rows' own
# values and the links table. A wrong number that looks right fails here.
#
#   Materials: Cost, Qty, Spare (never filled), Job (one job);
#              Line = {Cost} * {Qty}; Double line = {Line} * 2;
#              Gap = {Line} - {Spare} (a blank beside what may be an error);
#              Job name (lookup); later Third = {Cost} / 3, Third3 = {Third} * 3
#   Jobs:      Price, Customer (one); Material cost = sum of Line;
#              Margin = {Price} - {Material cost}; Customer phone (lookup)
#   Customers: Phone; Margin total = sum of Margin; Job count = count
class ComputedOracleTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    @owner = members(:owner)
    @write = Rows::Write.new(@owner)
    @customers = Page.add_table(created_by: @owner, title: "Customers")
    @jobs = Page.add_table(created_by: @owner, title: "Jobs")
    @materials = Page.add_table(created_by: @owner, title: "Materials")
    @f = {}
    @f[:customer_name] = @customers.fields.first
    @f[:job_name] = @jobs.fields.first
    @f[:material_name] = @materials.fields.first
    @f[:phone] = add_field(@customers, "Phone", "phone")
    @f[:price] = add_field(@jobs, "Price", "currency")
    @f[:customer] = add_field(@jobs, "Customer", "link", { "table" => @customers.id, "many" => false })
    @f[:jobs] = @customers.fields.reload.find { it.name == "Jobs" }
    @f[:cost] = add_field(@materials, "Cost", "currency")
    @f[:qty] = add_field(@materials, "Qty", "number")
    @f[:job] = add_field(@materials, "Job", "link", { "table" => @jobs.id, "many" => false })
    @f[:materials] = @jobs.fields.reload.find { it.name == "Materials" }
    @f[:line] = add_field(@materials, "Line", "formula", { "formula" => "{Cost} * {Qty}" })
    @f[:job_title] = add_field(@materials, "Job name", "lookup", { "link" => @f[:job].key, "field" => @f[:job_name].key })
    @f[:spare] = add_field(@materials, "Spare", "number")
    @f[:double_line] = add_field(@materials, "Double line", "formula", { "formula" => "{Line} * 2" })
    @f[:gap] = add_field(@materials, "Gap", "formula", { "formula" => "{Line} - {Spare}" })
    @f[:material_cost] = add_field(@jobs, "Material cost", "rollup", { "link" => @f[:materials].key, "field" => @f[:line].key, "function" => "sum" })
    @f[:margin] = add_field(@jobs, "Margin", "formula", { "formula" => "{Price} - {Material cost}" })
    @f[:customer_phone] = add_field(@jobs, "Customer phone", "lookup", { "link" => @f[:customer].key, "field" => @f[:phone].key })
    @f[:margin_total] = add_field(@customers, "Margin total", "rollup", { "link" => @f[:jobs].key, "field" => @f[:margin].key, "function" => "sum" })
    @f[:job_count] = add_field(@customers, "Job count", "rollup", { "link" => @f[:jobs].key, "field" => @f[:job_name].key, "function" => "count" })

    @acme = add(@customers, customer_name: "Acme", phone: "555 0100")
    @birch = add(@customers, customer_name: "Birch", phone: "555 0199")
    @roof = add(@jobs, job_name: "Roof", price: "5000", customer: [ @acme.id ])
    @deck = add(@jobs, job_name: "Deck", price: "1200.50", customer: [ @acme.id ])
    @gate = add(@jobs, job_name: "Gate", price: "300", customer: [ @birch.id ])
    @boards = add(@materials, material_name: "Boards", cost: "12.25", qty: "40", job: [ @deck.id ])
    @screws = add(@materials, material_name: "Screws", cost: "0.10", qty: "900", job: [ @deck.id ])
    @shingles = add(@materials, material_name: "Shingles", cost: "31.99", qty: "70", job: [ @roof.id ])
    @hinges = add(@materials, material_name: "Hinges", cost: "8.50", qty: "3", job: [ @gate.id ])
  end

  test "every computed value matches a plain recomputation after each change" do
    check "the tables are built"

    change(@screws, qty: "1200")
    check "a quantity changes"

    change(@deck, materials: { "add" => [ @hinges.id ] })
    check "a material moves to another job from the job's side"

    change(@shingles, job: [])
    check "a link is removed"

    change(@roof, customer: [ @birch.id ])
    check "a job moves to another customer"

    change(@birch, phone: "555 0123")
    check "a looked-up value changes"

    @write.trash(Page.find(@deck.id))
    check "a job goes to the trash"
    @write.restore(Page.find(@deck.id))
    check "and comes back"

    rows = [ @boards, @screws, @hinges ].map { |row| { "id" => row.id, "values" => { @f[:cost].key => "2.75" } } }
    Rows::Batch.new(@owner, @materials).call(rows: rows, add: [ { "values" => { @f[:material_name].key => "Paint", @f[:cost].key => "45",
      @f[:qty].key => "2", @f[:job].key => "Gate" } } ])
    check "a paste changes several rows and adds one"

    change(@screws, cost: "1000000000", qty: "1000000")
    check "a result too large to store, and what reads it in the same table"
    change(@screws, cost: "0.10")
    check "and back"
    change(@screws, cost: "100000000", qty: "6000000")
    check "a result that fits, whose double does not"
    change(@screws, cost: "0.10", qty: "1200")
    check "and back again"

    # The same inputs reached three ways give the same stored values.
    @f[:third] = add_field(@materials, "Third", "formula", { "formula" => "{Cost} / 3" })
    @f[:third3] = add_field(@materials, "Third3", "formula", { "formula" => "{Third} * 3" })
    check "a formula reading a formula, worked out as the fields are added"
    change(@boards, qty: "41")
    change(@boards, qty: "40")
    check "the same, after a row write"
    Rows::Write.new(@owner).recalculate_table(@materials, :all)
    check "the same, after the whole table is worked out again"

    Fields::Shape.new(@owner, @materials).update_options(@f[:line].reload, { "formula" => "{Cost} * {Qty} * 2" })
    perform_enqueued_jobs
    check "a formula changes" do |oracle|
      oracle.line = ->(cost, qty) { cost && qty ? cost * qty * 2 : nil }
    end

    Fields::Shape.new(@owner, @materials).delete(@f[:qty])
    perform_enqueued_jobs
    check "a field the formula reads is deleted" do |oracle|
      oracle.line = ->(*) { :error }
    end

    Fields::Shape.new(@owner, @materials).update_options(@f[:line].reload, { "formula" => "{Cost} * 3" })
    perform_enqueued_jobs
    check "the formula is fixed" do |oracle|
      oracle.line = ->(cost, _) { cost && cost * 3 }
    end

    hinges = Page.find(@hinges.id)
    @write.trash(hinges)
    hinges.reload.destroy_for_good(by: @owner)
    check "a material is deleted for good"
  end

  private
    Oracle = Struct.new(:line)

    # A number as datum stores it, worked out here on its own: 15
    # significant digits, below 10^15 either side of zero, else an error.
    def store(number)
      return number if number.nil? || number == :error

      return 0 if number.zero?

      rounded = BigDecimal(number.round(15 - number.exponent).to_s)
      return :error if rounded.abs >= BigDecimal("1e15")

      rounded.frac.zero? ? rounded.to_i : rounded.to_f
    end

    def read(stored) = BigDecimal(stored.to_s)

    def add(table, **values)
      result = @write.create(table, values.to_h { |name, value| [ @f.fetch(name).key, value ] })
      assert result.ok?, result.problems.to_sentence
      result.row
    end

    def change(row, **values)
      result = @write.update(Page.find(row.id), values.to_h { |name, value| [ @f.fetch(name).key, value ] })
      assert result.ok?, result.problems.to_sentence
    end

    def check(step)
      @oracle ||= Oracle.new(->(cost, qty) { cost && qty ? cost * qty : nil })
      yield @oracle if block_given?
      rows = Page.rows.where(parent_id: [ @customers.id, @jobs.id, @materials.id ]).to_a.index_by(&:id)
      live = rows.reject { |_, row| row.trashed? }
      linked = ->(field, row) { Link.where(field_id: field.id, from_id: row.id).order(:position, :id).pluck(:to_id).filter_map { live[it] } }
      number = ->(row, field) { (value = row.values[field.key]) && BigDecimal(value.to_s) }

      expected = {}
      live.each_value do |row|
        case row.parent_id
        when @materials.id
          cost = number.call(row, @f[:cost])
          line = store(@oracle.line.call(cost, (number.call(row, @f[:qty]) if Field.exists?(@f[:qty].id))))
          expected[[ row.id, :line ]] = line
          # What reads Line reads it as stored: an error stays one, beside a blank too.
          expected[[ row.id, :double_line ]] = line == :error ? :error : (line && store(read(line) * 2))
          expected[[ row.id, :gap ]] = line == :error ? :error : nil
          if @f[:third3]
            third = cost && store(cost.div(3, Formula::DIVISION_DIGITS))
            expected[[ row.id, :third ]] = third
            expected[[ row.id, :third3 ]] = third && store(read(third) * 3)
          end
          expected[[ row.id, :job_title ]] = linked.call(@f[:job], row).map(&:title).presence
        end
      end
      live.each_value do |row|
        next unless row.parent_id == @jobs.id

        lines = linked.call(@f[:materials], row).map { expected[[ it.id, :line ]] }
        cost = lines.include?(:error) ? :error : (lines.compact.empty? ? nil : store(lines.compact.sum(BigDecimal(0)) { read(it) }))
        price = number.call(row, @f[:price])
        expected[[ row.id, :material_cost ]] = cost
        expected[[ row.id, :margin ]] = cost == :error ? :error : (price && cost ? store(price - read(cost)) : nil)
        expected[[ row.id, :customer_phone ]] = linked.call(@f[:customer], row).map { it.values[@f[:phone].key] }.compact.presence
      end
      live.each_value do |row|
        next unless row.parent_id == @customers.id

        jobs = linked.call(@f[:jobs], row)
        margins = jobs.map { expected[[ it.id, :margin ]] }
        expected[[ row.id, :margin_total ]] = margins.include?(:error) ? :error : (margins.compact.empty? ? nil : store(margins.compact.sum(BigDecimal(0)) { read(it) }))
        expected[[ row.id, :job_count ]] = jobs.size
      end

      expected.each do |(id, name), want|
        got = live[id].values[@f.fetch(name).key]
        what = "#{step}: #{name} of #{live[id].title}"
        if want == :error
          assert Field::Types::Computed.error?(got), "#{what} should be an error, is #{got.inspect}"
        elsif want.is_a?(Numeric)
          assert_kind_of Numeric, got, what
          assert_equal BigDecimal(want.to_s), BigDecimal(got.to_s), what
        elsif want.nil?
          assert_nil got, what
        else
          assert_equal want, got, what
        end
      end
    end
end
