# datum refuses to start with a DATUM_TIME_ZONE that is not a time zone,
# saying so, rather than starting and giving a new workspace no zone. Once
# the workspace exists its own setting wins (Workspace#time_zone).
begin
  Datum.default_time_zone
rescue ArgumentError => error
  abort "datum cannot start: #{error.message}"
end
