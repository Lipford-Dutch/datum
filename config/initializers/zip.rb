# rubyzip (M13). Names with accents or emoji are marked as UTF-8 in the
# workspace export, and an entry that inflates past the size it declares
# stops reading (an .xlsx being imported).
require "zip"

Zip.unicode_names = true
Zip.validate_entry_sizes = true
