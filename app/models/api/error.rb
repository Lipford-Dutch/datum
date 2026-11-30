# A refusal the API answers with, in its one shape:
#   { "error": { "status": 422, "message": "…", "problems": [ { "message": "…", "field": "f3", "row": 0 } ] } }
# The message is the sentences the web UI shows; problems list each one,
# with the field (by key) or the row (by its place in the request) it is about.
class Api::Error < StandardError
  NOT_FOUND = "There is no such page, or you do not have access to it.".freeze

  attr_reader :status, :problems

  def initialize(status, message, problems: nil)
    @status = status
    @problems = problems || [ { "message" => message } ]
    super(message)
  end

  def self.not_found(message = NOT_FOUND) = new(404, message)

  # sentences: strings, or problem hashes with a "message".
  def self.invalid(sentences, status: 422)
    problems = Array(sentences).map { it.is_a?(Hash) ? it.stringify_keys : { "message" => it.to_s } }
    new(status, problems.map { it["message"] }.uniq.join(" "), problems: problems)
  end

  def as_json(*) = { "error" => { "status" => status, "message" => message, "problems" => problems } }
end
