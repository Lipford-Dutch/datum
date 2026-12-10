# The API and MCP sign in with an agent's token, Authorization: Bearer
# <token>, on every request, and with nothing else: no session cookie is
# read, so a browser's session never works here, and a token never works
# for the web (its controllers read only the cookie). No token, an unknown,
# revoked or expired one, or one whose agent is deactivated answers 401
# with a sentence; past the token's rate limit, 429 with Retry-After.
module TokenAuthentication
  extend ActiveSupport::Concern

  MISSING = "Send an API token: Authorization: Bearer <token>.".freeze
  REFUSED = "This API token does not work: it is unknown, revoked or expired, or its agent is deactivated.".freeze
  LIMITED = "Too many requests with this token. Try again in %d seconds.".freeze

  included do
    before_action :authenticate_token
  end

  private
    attr_reader :current_token

    def current_agent = current_token&.member

    def authenticate_token
      text = bearer_token
      return refuse_token(MISSING) if text.nil?

      @current_token = Token.authenticate(text)
      return refuse_token(REFUSED) unless @current_token

      allowed, retry_after, remaining, limit = Api::RateLimit.hit(@current_token)
      response.headers["RateLimit-Limit"] = limit.to_s
      response.headers["RateLimit-Remaining"] = remaining.to_s
      response.headers["RateLimit-Reset"] = retry_after.to_s
      unless allowed
        response.headers["Retry-After"] = retry_after.to_s
        return refuse_token(format(LIMITED, retry_after), status: 429)
      end
      @current_token.used_from(request.remote_ip)
    end

    def bearer_token
      scheme, text = request.authorization.to_s.split(" ", 2)
      text.strip if scheme&.casecmp?("Bearer") && text.present?
    end

    # Answered in the shape of the caller (the API's error, or MCP's JSON-RPC).
    def refuse_token(message, status: 401)
      response.headers["WWW-Authenticate"] = %(Bearer realm="datum") if status == 401
      render_token_refusal(message, status)
    end
end
