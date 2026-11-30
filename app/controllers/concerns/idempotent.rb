# A POST to the API with an Idempotency-Key header answers, for a repeat
# within 24 hours, the first answer again (with Idempotent-Replayed: true),
# so a retry cannot add a second row. A repeat while the first is still
# being answered gets 409; the same key with another request, 422.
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
      return replay(claim, fingerprint) unless claim&.previously_new_record?

      begin
        yield
      rescue StandardError
        claim.destroy
        raise
      end
      return claim.destroy if response.status >= 500 || response.status == 429

      claim.update!(status: response.status, body: response.body)
    end

    def replay(claim, fingerprint)
      return render_error(Api::Error.invalid([ "This Idempotency-Key is still being answered. Try again in a moment." ], status: 409)) if claim.nil? || !claim.answered?
      return render_error(Api::Error.invalid([ "This Idempotency-Key was used for a different request." ])) unless claim.fingerprint == fingerprint

      response.headers["Idempotent-Replayed"] = "true"
      render json: claim.body, status: claim.status
    end
end
