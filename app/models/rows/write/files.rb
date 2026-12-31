# Part of Rows::Write: a row's files follow its attachment values. The blobs
# the values name are attached; the ones no value names any more are purged.
module Rows::Write::Files
  def self.sync(rows, fields)
    keys = fields.select { it.type == "attachment" }.map(&:key)
    rows.each do |row|
      wanted = keys.flat_map { Array(row.values[it]).grep(String) }.filter_map { ActiveStorage::Blob.find_signed(it)&.id }
      attached = row.files_attachments.to_a
      (wanted - attached.map(&:blob_id)).each { row.files.attach(ActiveStorage::Blob.find(it)) }
      attached.reject { it.blob_id.in?(wanted) }.each(&:purge_later)
    end
  end
end
