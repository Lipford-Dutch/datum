# Append-only workspace event log for pull-based agents and poll triggers
# (v0.2.0: GET /api/v1/events?after=). Written transactionally inside
# Rows::Write (and its Recalc, for values worked out again on rows nobody
# edited), Page::Body, Comments::Write, and Fields::Shape; pruned after
# RETENTION by PruneOldEventsJob; filtered and redacted through Access at read
# time (Api::Events).
class Event < ApplicationRecord
  RETENTION = 30.days

  KINDS = %w[
    row.created row.updated row.deleted row.restored
    page.body_updated
    comment.created comment.updated comment.deleted
    field.created field.updated field.deleted
    table.recalculated
  ].freeze

  belongs_to :member, optional: true

  attribute :payload, :json, default: -> { {} }

  validates :kind, inclusion: { in: KINDS }

  def self.record!(kind:, page:, table: nil, member: nil, payload: {})
    create!(
      kind: kind.to_s,
      page_id: page.id,
      table_id: table&.id,
      member_id: member&.id,
      payload: payload.stringify_keys,
      created_at: Time.current
    )
  end

  # Many at once, in one statement: { kind:, page_id:, table_id:, member_id:, payload: }.
  def self.record_batch!(records)
    return if records.empty?

    now = Time.current
    rows = records.map do |rec|
      {
        kind: rec.fetch(:kind).to_s,
        page_id: rec.fetch(:page_id),
        table_id: rec[:table_id],
        member_id: rec[:member_id],
        payload: (rec[:payload] || {}).stringify_keys, # the json attribute writes it (JSON text here would be stored as a string)
        created_at: now
      }
    end
    insert_all!(rows)
  end

  def self.prune!(before: RETENTION.ago)
    where("created_at < ?", before).delete_all
  end
end
