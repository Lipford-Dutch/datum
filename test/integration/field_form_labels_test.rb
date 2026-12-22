require "test_helper"

# B29: every label in the add-field form, and in a formula field's own
# controls, names an input that is there: clicking it focuses the input and
# a screen reader reads its name.
class FieldFormLabelsTest < ActionDispatch::IntegrationTest
  setup do
    @jobs = create_jobs_table
    sign_in_as members(:owner)
  end

  test "the add-field form's Formula and number-format labels are tied to their inputs" do
    get page_path(@jobs.table)
    assert_response :success
    assert_select "label[for=field_options_formula]", text: "Formula"
    assert_select "textarea#field_options_formula[name='field[options][formula]']"
    assert_select "label[for=field_options_format]"
    assert_select "select#field_options_format[name='field[options][format]']"
    assert_no_orphan_labels
  end

  test "a formula field's own controls are tied too" do
    result = Fields::Shape.new(members(:owner), @jobs.table).add(name: "Double", type: "formula", options: { "formula" => "{Price} * 2" })
    field = result.field
    get edit_page_field_path(@jobs.table, field)
    assert_response :success
    assert_select "label[for=field_options_formula#{field.id}]", text: "Formula"
    assert_select "textarea#field_options_formula#{field.id}"
    assert_no_orphan_labels
  end

  private
    def assert_no_orphan_labels
      ids = css_select("[id]").map { it["id"] }
      orphans = css_select("label[for]").map { it["for"] }.reject { ids.include?(it) }
      assert_empty orphans, "labels for inputs that are not there"
    end
end
