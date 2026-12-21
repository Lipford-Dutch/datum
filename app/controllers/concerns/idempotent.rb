# A POST to the API with an Idempotency-Key header answers, for a repeat
# within 24 hours, the first answer again (with Idempotent-Replayed: true),
# so a retry cannot add a second row. What is kept is the status and the
# ids of what was made (IdempotencyKey); a repeat reads them again through
# the controller's replay, as the agent is now, so a value they may no
# longer see is never sent from the first answer (404 if they may not see
# the thing at all). A repeat while the first is still being answered gets
# 409; the same key with another request, 422. Refusals are not kept.
module Idempotent
  extend ActiveSupport::Concern

  included do
    around_action :idempotently, if: -> { request.post? && request.headers["Idempotency-Key"].present? }
  end

  private
    def idempotently
      key = request.headers["Idempotency-Key"].to_s
      return render_error(Api::Error.invalid([ "Idempotency-Key is at most #{IdempotencyKey::MAXIMUM} characters." ])) if key.length > IdempotencyKey::MAXIMUM

      fingerprint = IdempotencyKey.fingerprint(request)
      claim = IdempotencyKey.claim(current_agent, key, fingerprint)
      return replay_claim(claim, fingerprint) unless claim&.previously_new_record?

      begin
        yield
      rescue StandardError
        claim.destroy
        raise
      end
      response.successful? ? claim.answered!(response.status, response.body) : claim.destroy
    end

    def replay_claim(claim, fingerprint)
      return render_error(Api::Error.invalid([ "This Idempotency-Key is still being answered. Try again in a moment." ], status: 409)) if claim.nil? || !claim.answered?
      return render_error(Api::Error.invalid([ "This Idempotency-Key was used for a different request." ])) unless claim.fingerprint == fingerprint

      response.headers["Idempotent-Replayed"] = "true"
      render json: replay_answer(claim), status: claim.status
    end

    # The first answer, read again; a controller whose answer is more than
    # the things it made (a batch) reads the claim itself.
    def replay_answer(claim) = replay(claim.ids, many: claim.many?)
end
