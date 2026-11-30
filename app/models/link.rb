# One side of a link between two rows (M6): the link field on the from row's
# table, the from row, the to row, and its position in the from row's list.
# Each link is kept from both sides, so the partner field has the line back.
# Written only by Rows::Write::Links, inside a row write; the rows' vals
# mirror these lines. A row or field deleted for good takes its lines with
# it (the foreign keys cascade).
class Link < ApplicationRecord
  belongs_to :field
  belongs_to :from, class_name: "Page"
  belongs_to :to, class_name: "Page"
end
