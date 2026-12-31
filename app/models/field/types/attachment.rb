# Files: Active Storage blobs attached to the row, with their signed ids in
# the row's value. A value may name a file just uploaded or one already on
# this row, never a file that belongs to something else, except that a bulk
# copy of a table (#96) names the files of the source table's rows: the copy
# shares the stored file, which Active Storage purges only once nothing
# else is attached to it.
#
# A submitted value is a list (replacing the list), or { add: [files],
# remove: [signed ids] } (as the grid sends it), changed in the list as it is
# now, so what someone else did to it meanwhile stays (#234). Something in the
# stored list that is not text is no file: it is not shown, and stays where it is.
class Field::Types::Attachment < Field::Type
  MAXIMUM = 20

  def self.sortable? = false

  def cast(raw, row: nil, from: nil)
    current = row ? Array(row.values[key]) : []
    raw = changes?(raw) ? changed_list(raw, current) : raw.values if raw.is_a?(Hash)
    items = given(raw)
    return nil if items.empty?
    invalid "can hold at most #{MAXIMUM} files" if items.size > MAXIMUM

    no_files = current.grep_v(String)
    items.map { it.in?(no_files) ? it : signed_id(it, row, from) }.uniq
  end

  def format(value) = blobs(value).map { it.filename.to_s }.join(", ")

  def json(value) = value || []

  # The row form sends the signed ids of the files it keeps.
  def input(value) = Array(value).grep(String)

  def convert(_value, from:) = nil

  # The files of a value, in its order; ids that no longer resolve are skipped,
  # as is anything else in it.
  def blobs(value)
    Array(value).grep(String).filter_map { ActiveStorage::Blob.find_signed(it) }
  end

  # Whether a value names this file, told from its signed ids alone.
  def holds?(value, blob_id)
    Array(value).grep(String).any? { ActiveStorage.verifier.verified(it, purpose: :blob_id) == blob_id }
  end

  private
    def given(raw) = Array(raw).reject { it.is_a?(String) && it.strip.empty? }

    # Not a list sent as an object, whose keys are its positions.
    def changes?(raw) = raw.key?("add") || raw.key?("remove")

    def changed_list(ops, current)
      invalid "changes with add and remove, lists of files" if (ops.keys - %w[add remove]).any?

      kept = current - given(ops["remove"])
      kept + (given(ops["add"]) - kept)
    end

    def signed_id(item, row, from = nil)
      return upload(item).signed_id if item.respond_to?(:original_filename) && item.respond_to?(:read)
      invalid "has a file that could not be found" unless item.is_a?(String)

      blob = ActiveStorage::Blob.find_signed(item)
      invalid "has a file that could not be found" unless blob && usable?(blob, row, from)
      item
    end

    # A file attached to nothing yet (just uploaded), or one this row holds,
    # whatever else holds it too (a duplicated table's rows share files, #96);
    # for a bulk copy, also one a row of the table it copies holds. Never a
    # file only other rows (or other records) hold.
    def usable?(blob, row, from)
      holders = blob.attachments.to_a
      return true if holders.empty?

      pages = holders.select { it.record_type == "Page" }.map(&:record_id)
      return true if row && pages.include?(row.id)

      from.present? && Page.rows.where(parent_id: from.id, id: pages).exists?
    end

    def upload(file)
      invalid "can hold files of at most #{Datum.max_upload_mb} MB each" if file.size > Datum.max_upload_bytes
      ActiveStorage::Blob.create_and_upload!(io: file, filename: file.original_filename, content_type: file.content_type)
    end
end
