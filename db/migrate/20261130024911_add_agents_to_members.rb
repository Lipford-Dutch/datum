# M11: agents are members with no email or password, added by a person (their owner).
class AddAgentsToMembers < ActiveRecord::Migration[8.1]
  def change
    change_column_null :members, :email, true
    change_column_null :members, :password_digest, true
    add_reference :members, :owner, foreign_key: { to_table: :members }
  end
end
