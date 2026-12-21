# What an API POST sent with an Idempotency-Key did (M11): its status and
# the ids of what it made, so a retry of the same request within LIFETIME
# gets the same answer instead of doing the work twice. Never the answer's
# values: a repeat reads what was made again, through Access, as the agent
# is now (Idempotent#replay), so a replay is not a second way out for a
# value the agent may no longer see. Keys belong to the agent. A key is
# claimed by inserting it before the work starts (unique per agent), so of
# two requests at once with one key only one does the work; the other is
# told to try again. The same key with a different request is refused.
# Old keys are removed by RemoveOldIdempotencyKeysJob, and an agent's when
# it is deactivated.
class IdempotencyKey < ApplicationRecord
  LIFETIME = 24.hours
  MAXIMUM = 255

  belongs_to :member

  attribute :resource_ids, :json

  scope :expired, -> { where(created_at: ...LIFETIME.ago) }

  # What tells one request from another: its body as JSON, so the spaces
  # in it and the order of an object's keys make no difference.
  def self.fingerprint(request)
    OpenSSL::Digest::SHA256.hexdigest([ request.method, request.path, canonical(request.raw_post.to_s) ].join("\n"))
  end

  def self.canonical(text)
    JSON.generate(sorted(JSON.parse(text)))
  rescue JSON::JSONError
    text
  end

  def self.sorted(value)
    case value
    when Hash then value.sort_by(&:first).to_h { |key, inner| [ key, sorted(inner) ] }
    when Array then value.map { sorted(it) }
    else value
    end
  end
  private_class_method :canonical, :sorted

  # The stored key, or a new claim; nil when another request holds it now.
  def self.claim(member, key, fingerprint)
    where(member: member).expired.delete_all
    create!(member: member, key: key, fingerprint: fingerprint, created_at: Time.current)
  rescue ActiveRecord::RecordNotUnique
    find_by(member: member, key: key)
  end

  def answered? = status.present?

  # Records what the answer named: the id of the thing in "data", or of each
  # in a list; for a batch (rows and added), the ids of each list, how many
  # values it saved, the ids it trashed and what it refused (the agent's
  # own input, never a value read from a row).
  def answered!(status, body)
    data = JSON.parse(body.to_s)["data"] rescue nil
    update!(status: status, resource_ids: self.class.kept(data))
  end

  def self.kept(data)
    ids_of = ->(list) { Array(list).filter_map { it["id"] if it.is_a?(Hash) } }
    if data.is_a?(Hash) && data["rows"].is_a?(Array) && data["added"].is_a?(Array)
      { "ids" => ids_of.(data["rows"]), "added" => ids_of.(data["added"]), "trashed" => data["trashed"], "saved" => data["saved"], "refused" => data["refused"], "batch" => true }
    elsif data.is_a?(Array)
      { "ids" => ids_of.(data), "many" => true }
    else
      { "ids" => [ data.is_a?(Hash) ? data["id"] : nil ].compact, "many" => false }
    end
  end

  def ids = Array(resource_ids&.dig("ids"))
  def many? = resource_ids&.dig("many") == true

  # A batch's answer as kept: { ids, added, trashed, saved, refused }.
  def batch = resource_ids.to_h.slice("ids", "added", "trashed", "saved", "refused")
end
