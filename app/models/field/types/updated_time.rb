# When any of the row changed last (a value, its title or its body): the
# row's own updated_at, read on the workspace's clock.
class Field::Types::UpdatedTime < Field::Types::CreatedTime
  def read(row) = row.updated_at

  private
    def column = "updated_at"
end
