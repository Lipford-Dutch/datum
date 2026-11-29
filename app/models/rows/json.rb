# A row as the grid (and later the API) reads it: its id, title, position and
# { field key => value } in each type's JSON form.
module Rows::Json
  def self.row(row, fields)
    {
      id: row.id,
      title: row.name,
      position: row.position,
      values: fields.to_h { [ it.key, it.value_type.json(it.value_type.read(row)) ] },
      created_at: row.created_at.utc.iso8601,
      updated_at: row.updated_at.utc.iso8601
    }
  end
end
