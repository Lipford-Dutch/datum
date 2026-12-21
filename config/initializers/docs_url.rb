# datum refuses to start with a DATUM_DOCS_URL that is not a web address,
# saying so (#100).
begin
  Datum.docs_url
rescue ArgumentError => error
  abort "datum cannot start: #{error.message}"
end
