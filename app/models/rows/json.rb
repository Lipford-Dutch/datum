# A row as the grid (and later the API) reads it: its id, title, position and
# { field key => value } in each type's JSON form. When the table has
# attachment fields, files describes the row's files by the signed id its
# values hold: { name, type, url, thumbnail } (thumbnail for images only).
module Rows::Json
  def self.row(row, fields, files: nil)
    {
      id: row.id,
      title: row.name,
      position: row.position,
      values: fields.to_h { [ it.key, it.value_type.json(it.value_type.read(row)) ] },
      files: files,
      created_at: row.created_at.utc.iso8601,
      updated_at: row.updated_at.utc.iso8601
    }.compact
  end

  # Many rows, their files read in one go.
  def self.rows(rows, fields)
    return rows.map { row(it, fields) } unless fields.any? { it.type == "attachment" }

    ActiveRecord::Associations::Preloader.new(records: rows, associations: { files_attachments: :blob }).call
    rows.map { row(it, fields, files: files_of(it)) }
  end

  def self.files_of(row)
    urls = Rails.application.routes.url_helpers
    row.files_attachments.to_h do |attachment|
      blob = attachment.blob
      thumbnail = urls.rails_representation_path(blob.variant(resize_to_limit: [ 64, 64 ]), only_path: true) if blob.image? && blob.variable?
      [ blob.signed_id, { name: blob.filename.to_s, type: blob.content_type, url: urls.rails_blob_path(blob, only_path: true), thumbnail: thumbnail }.compact ]
    end
  end
end
