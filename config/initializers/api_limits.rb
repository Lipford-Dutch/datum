# datum refuses to start with a DATUM_API_RATE_LIMIT that is not a whole
# number, saying so (M11).
begin
  Datum.api_rate_limit
rescue ArgumentError => error
  abort "datum cannot start: #{error.message}"
end
