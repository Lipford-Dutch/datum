# datum refuses to start with a DATUM_TIME_ZONE that is not a time zone,
# saying so, rather than starting and failing every row write that works
# out TODAY() or NOW().
begin
  Datum.time_zone
rescue ArgumentError => error
  abort "datum cannot start: #{error.message}"
end
