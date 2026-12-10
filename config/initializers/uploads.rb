# datum refuses to start with a DATUM_MAX_UPLOAD_MB that is not a whole
# number, saying so.
begin
  Datum.max_upload_bytes
rescue ArgumentError => error
  abort "datum cannot start: #{error.message}"
end
