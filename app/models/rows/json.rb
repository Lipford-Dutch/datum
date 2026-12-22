# A row as the grid (and later the API) reads it: its id, title, position and
# { field key => value } in each type's JSON form. When the table has
# attachment fields, files describes the row's files by the signed id its
# values hold: { name, type, url, thumbnail } (thumbnail for images only,
# and only where previews can be made: Datum.previews?).
#
# M6: values of links, lookups, rollups and formulas are read for the
# reader (access), so a linked table they may not view shows only a count
# (Computed::Reading); recalculating: true marks a row whose computed values
# a background task has not reached yet.
module Rows::Json
  def self.row(row, fields, access:, files: nil, reading: nil)
    reading ||= Computed::Reading.new(row.parent, fields, [ row ], access)
    {
      id: row.id,
      title: row.name,
      position: row.position,
      values: fields.to_h { [ it.key, reading.json(it, row) ] },
      files: files,
      recalculating: (true if reading.recalculating?(row)),
      created_at: row.created_at.utc.iso8601,
      updated_at: row.updated_at.utc.iso8601
    }.compact
  end

  # Many rows (of one table), their files and linked titles read in one go.
  def self.rows(rows, fields, access:)
    return [] if rows.empty?

    reading = Computed::Reading.new(rows.first.parent, fields, rows, access)
    return rows.map { row(it, fields, access: access, reading: reading) } unless fields.any? { it.type == "attachment" }

    ActiveRecord::Associations::Preloader.new(records: rows, associations: { files_attachments: :blob }).call
    rows.map { row(it, fields, access: access, files: files_of(it), reading: reading) }
  end
  def self.files_of(row)
    urls = Rails.application.routes.url_helpers
    row.files_attachments.to_h do |attachment|
      blob = attachment.blob
      thumbnail = urls.rails_representation_path(blob.variant(resize_to_limit: [ 64, 64 ]), only_path: true) if blob.image? && blob.variable? && Datum.previews?
      [ blob.signed_id, { name: blob.filename.to_s, type: blob.content_type, url: urls.rails_blob_path(blob, only_path: true), thumbnail: thumbnail }.compact ]
    end
  end
end
