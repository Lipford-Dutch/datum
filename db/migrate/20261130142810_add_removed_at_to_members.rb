# A removed member (#54) is kept as a row the history can name, with no
# email, password or access: removed_at says when.
class AddRemovedAtToMembers < ActiveRecord::Migration[8.1]
  def change
    add_column :members, :removed_at, :datetime
  end
end
