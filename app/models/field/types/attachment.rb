# Files: Active Storage blobs attached to the row, with their signed ids in
# the row's value. A value may name a file just uploaded or one already on
# this row, never a file that belongs to something else, except that a bulk
# copy of a table (#96) names the files of the source table's rows: the copy
# shares the stored file, which Active Storage purges only once nothing
# else is attached to it.
class Field::Types::Attachment < Field::Type
  MAXIMUM = 20

  def self.sortable? = false

  def cast(raw, row: nil, from: nil)
    raw = raw.values if raw.is_a?(Hash)
    items = Array(raw).reject { it.is_a?(String) && it.strip.empty? }
    return nil if items.empty?
    invalid "can hold at most #{MAXIMUM} files" if items.size > MAXIMUM

    items.map { signed_id(it, row, from) }.uniq
  end

  def format(value) = blobs(value).map { it.filename.to_s }.join(", ")

  def json(value) = value || []

  # The row form sends the signed ids of the files it keeps.
  def input(value) = Array(value)

  def convert(_value, from:) = nil

  # The files of a value, in its order; ids that no longer resolve are skipped.
  def blobs(value)
    Array(value).filter_map { ActiveStorage::Blob.find_signed(it) }
  end

  private
    def signed_id(item, row, from = nil)
      return upload(item).signed_id if item.respond_to?(:original_filename) && item.respond_to?(:read)
      invalid "has a file that could not be found" unless item.is_a?(String)

      blob = ActiveStorage::Blob.find_signed(item)
      invalid "has a file that could not be found" unless blob && usable?(blob, row, from)
      item
    end

    # A file of this row (or a new upload), or for a bulk copy one attached
    # to a row of the table it copies, whatever else it is attached to.
    def usable?(blob, row, from)
      return true if blob.attachments.all? { it.record_type == "Page" && it.record_id == row&.id }

      from.present? && Page.rows.where(parent_id: from.id, id: blob.attachments.where(record_type: "Page").select(:record_id)).exists?
    end

    def upload(file)
      invalid "can hold files of at most #{Datum.max_upload_mb} MB each" if file.size > Datum.max_upload_bytes
      ActiveStorage::Blob.create_and_upload!(io: file, filename: file.original_filename, content_type: file.content_type)
    end
end
