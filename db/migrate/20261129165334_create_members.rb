class CreateMembers < ActiveRecord::Migration[8.1]
  def change
    create_table :members do |t|
      t.string :name, null: false
      t.string :email, null: false
      t.string :password_digest, null: false
      t.string :kind, null: false, default: "person"
      t.string :role, null: false
      t.datetime :deactivated_at

      t.timestamps
    end
    add_index :members, :email, unique: true
  end
end
