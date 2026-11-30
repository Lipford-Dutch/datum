# The change log: who changed which field of a page, from what, to what, and
# when. On a row, field_key is the field whose value changed; on a table, the
# field whose definition changed (added, renamed, moved, retyped, deleted),
# with the definitions as the values. nil is blank. Written by Rows::Write
# and Fields::Shape; shown in M10. Who made it is a member, or (M8) a public
# form, whose view may have been deleted since: form_id stays, or (M12) a
# rule, which may have been deleted since too: rule_id stays.
class Change < ApplicationRecord
  belongs_to :page
  belongs_to :member, optional: true
  belongs_to :form, class_name: "View", optional: true
  belongs_to :rule, optional: true

  validates :member, presence: true, unless: -> { form_id || rule_id }

  attribute :old_value, :json
  attribute :new_value, :json
end
