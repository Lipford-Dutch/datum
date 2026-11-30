# M13: the changes an import made carry its id, so the log shows the import
# as one event rather than a change per value.
class AddImportToChanges < ActiveRecord::Migration[8.1]
  def change
    add_column :changes, :import_id, :integer
    add_index :changes, [ :page_id, :import_id ], where: "import_id IS NOT NULL"
  end
end
