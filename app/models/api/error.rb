# A refusal the API answers with, in its one shape:
#   { "error": { "status": 422, "code": "validation_error", "retryable": false,
#                "message": "…", "problems": [ { "message": "…", "field": "f3", "row": 0 } ] } }
# The message is the sentences the web UI shows; problems list each one,
# with the field (by key) or the row (by its place in the request) it is about.
class Api::Error < StandardError
  NOT_FOUND = "There is no such page, or you do not have access to it.".freeze

  CODES = {
    400 => "bad_request",
    401 => "unauthorized",
    403 => "forbidden",
    404 => "not_found",
    409 => "conflict",
    413 => "payload_too_large",
    422 => "validation_error",
    429 => "rate_limited",
    503 => "service_unavailable",
    507 => "insufficient_storage"
  }.freeze
  RETRYABLE_STATUSES = [ 409, 429, 503 ].freeze

  attr_reader :status, :code, :retryable, :problems

  # What the refused change had already started, named beside the error as an
  # answer names it: { "task" => …, "tasks" => … } (Api::Base#with_tasks).
  attr_accessor :tasks

  def initialize(status, message, problems: nil, code: nil, retryable: nil)
    @status = status
    @code = (code || CODES.fetch(status, "error")).to_s
    @retryable = retryable.nil? ? RETRYABLE_STATUSES.include?(status) : retryable
    @problems = problems || [ { "message" => message } ]
    super(message)
  end

  def self.not_found(message = NOT_FOUND) = new(404, message)

  # sentences: strings, or problem hashes with a "message".
  def self.invalid(sentences, status: 422, code: nil, retryable: nil)
    problems = Array(sentences).map { it.is_a?(Hash) ? it.stringify_keys : { "message" => it.to_s } }
    new(status, problems.map { it["message"] }.uniq.join(" "), problems: problems, code: code, retryable: retryable)
  end

  def as_json(*)
    { "error" => { "status" => status, "code" => code, "retryable" => retryable, "message" => message, "problems" => problems } }.merge(tasks || {})
  end
end
