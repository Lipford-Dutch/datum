# M15: the workspace's time zone (an IANA name such as America/New_York;
# null until saved, read as DATUM_TIME_ZONE or UTC), the workspace date the
# time-reading formulas were last worked out for, and what the sample
# workspace made (JSON: the ids of its pages, tables, rows, fields, views and
# rules), so removing it removes that and nothing else.
class AddTimeZoneToWorkspaces < ActiveRecord::Migration[8.1]
  def change
    add_column :workspaces, :time_zone, :string
    add_column :workspaces, :today_on, :date
    add_column :workspaces, :demo, :text, null: false, default: "{}"
  end
end
