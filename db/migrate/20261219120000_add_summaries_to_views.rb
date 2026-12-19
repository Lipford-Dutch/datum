class AddSummariesToViews < ActiveRecord::Migration[8.1]
  def change
    add_column :views, :summaries, :text, default: "{}", null: false
  end
end
