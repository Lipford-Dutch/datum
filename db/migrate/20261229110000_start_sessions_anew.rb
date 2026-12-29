# Every session ends and everyone signs in once more: the session cookie has a
# new name. New sessions' ids start past any given out before. A later
# migration that rebuilds this table must keep its place in sqlite_sequence
# (test/integration/session_ids_test.rb). It is main.sqlite_sequence here
# because a table rebuilt earlier in the same run leaves a temporary one.
class StartSessionsAnew < ActiveRecord::Migration[8.1]
  FLOOR = 2**40

  def up
    execute("DELETE FROM sessions")
    given_out = select_value("SELECT max(seq) FROM main.sqlite_sequence WHERE name = 'sessions'").to_i
    start = [ given_out, FLOOR ].max + SecureRandom.random_number(FLOOR)
    execute("DELETE FROM main.sqlite_sequence WHERE name = 'sessions'")
    execute("INSERT INTO main.sqlite_sequence (name, seq) VALUES ('sessions', #{start})")
  end

  def down
    raise ActiveRecord::IrreversibleMigration, "To go back to an earlier version, stop datum and restore the backup from before the update (docs/INSTALL.md)."
  end
end
