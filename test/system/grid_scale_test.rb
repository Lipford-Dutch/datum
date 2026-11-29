require "application_system_test_case"

# The grid at the size datum promises: 10,000 rows of 30 fields. Only the
# rows on screen are in the page, and a jump to the end shows the last rows
# with their data quickly. One test, so the gate stays quick.
class GridScaleTest < ApplicationSystemTestCase
  ROWS = 10_000

  test "10,000 rows of 30 fields: a jump to the end is quick and the page holds only the rows on screen" do
    table = seed_big_table
    sign_in_as members(:viewer)
    visit page_path(table)
    assert_selector "[role=row][data-row] .grid-cell__title", text: "Row 0"
    assert_equal (ROWS + 1).to_s, find("[role=grid]")["aria-rowcount"]

    elapsed = page.evaluate_async_script(<<~JS, ROWS)
      const [ rows, done ] = arguments
      const viewport = document.querySelector("[role=grid]")
      const started = performance.now()
      viewport.scrollTop = viewport.scrollHeight
      const check = () => {
        const last = viewport.querySelector(`[role=row][aria-rowindex="${rows + 1}"]:not(.grid-row--loading) .grid-cell__title`)
        if (last && last.textContent === `Row ${rows - 1}`) done(performance.now() - started)
        else requestAnimationFrame(check)
      }
      check()
    JS

    assert_selector "[role=row][aria-rowindex='#{ROWS}'] .grid-cell__title", text: "Row #{ROWS - 2}"
    assert_selector "[role=row][aria-rowindex='#{ROWS}'] [aria-colindex='2']", text: /\AText \d+\z/
    assert_operator all("[role=rowgroup] [role=row]", visible: :all).size, :<, 100
    assert_operator elapsed, :<, 2000, "the jump to the end took #{elapsed.round} ms"
    assert_text "10,000 rows"
    puts "jump to the end: #{elapsed.round} ms" if ENV["SHOW_TIMES"]
  end

  private
    def seed_big_table
      owner = members(:owner)
      table = Page.add_table(created_by: owner, title: "Big")
      shape = Fields::Shape.new(owner, table)
      kinds = [ [ "text", {} ] ] * 9 + [ [ "number", {} ] ] * 8 + [ [ "date", {} ] ] * 4 +
        [ [ "single_select", { choices: %w[Open Waiting Done] } ] ] * 4 + [ [ "checkbox", {} ] ] * 2 +
        [ [ "multi_select", { choices: %w[Red Green Blue] } ] ] * 2
      kinds.each_with_index { |(type, options), index| shape.add(name: "#{type} #{index}", type: type, options: options) }
      fields = table.fields.reload.to_a
      assert_equal 30, fields.size

      now = Time.current
      rows = ROWS.times.map do |i|
        vals = fields.to_h { |field| [ field.key, sample(field, i) ] }.compact
        { parent_id: table.id, kind: "row", title: vals[fields.first.key], position: i, vals: JSON.generate(vals),
          created_by_id: owner.id, created_at: now, updated_at: now }
      end
      rows.each_slice(2_000) { Page.insert_all(it) }
      table
    end

    def sample(field, i)
      case field.type
      when "text" then field.primary? ? "Row #{i}" : "Text #{(i * 7919) % 1000}"
      when "number" then (i * 31) % 1000
      when "date" then (Date.new(2026, 1, 1) + (i % 365)).iso8601
      when "single_select" then field.value_type.choices[i % 3]["id"]
      when "checkbox" then (true if i.even?)
      when "multi_select" then [ field.value_type.choices[i % 3]["id"] ]
      end
    end
end
