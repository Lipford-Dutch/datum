# M7: what a board and a calendar keep beside the settings every view has.
# A board groups by group_by (a single select field); a calendar places rows
# by date_field, spanning to end_date_field when it has one.
class AddBoardAndCalendarToViews < ActiveRecord::Migration[8.1]
  def change
    add_column :views, :card_fields, :text, null: false, default: "[]"
    add_column :views, :hidden_columns, :text, null: false, default: "[]"
    add_column :views, :collapsed_columns, :text, null: false, default: "[]"
    add_column :views, :date_field, :string
    add_column :views, :end_date_field, :string
  end
end
