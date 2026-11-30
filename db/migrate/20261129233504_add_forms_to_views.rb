# M8: the form layout. A view keeps its form's settings and the digest of its
# public link's token. A row sent through a public form is made by the form,
# not a member: its change log names the form (changes.form_id), and the row
# has no member as its creator.
class AddFormsToViews < ActiveRecord::Migration[8.1]
  def change
    add_column :views, :form_settings, :text, null: false, default: "{}"
    add_column :views, :form_token_digest, :string
    add_index :views, :form_token_digest, unique: true

    # The view may be deleted later; the log keeps its id and reads it as a
    # deleted form, so there is no foreign key.
    add_column :changes, :form_id, :integer
    add_index :changes, :form_id
    change_column_null :changes, :member_id, true
    add_check_constraint :changes, "member_id IS NOT NULL OR form_id IS NOT NULL", name: "changes_have_an_actor"

    change_column_null :pages, :created_by_id, true
  end
end
