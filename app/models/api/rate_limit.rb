# The API's limit per token: Datum.api_rate_limit requests in each minute,
# counted in the cache (as the sign-in limits are). Keyed on the token, not
# the address, so one agent cannot take another's share, and a busy agent
# behind a shared address is not held up by its neighbours.
class Api::RateLimit
  WINDOW = 60 # seconds

  # [allowed, seconds until the window ends, remaining requests, limit]
  def self.hit(token, limit: Datum.api_rate_limit, now: Time.current)
    window = now.to_i / WINDOW
    key = "api:token:#{token.id}:#{window}"
    count = DiskFull.cache.increment(key, 1, expires_in: WINDOW * 2)
    count ||= DiskFull.cache.write(key, 1, expires_in: WINDOW * 2) && 1
    used = count.to_i
    remaining = [ limit - used, 0 ].max
    reset = WINDOW - (now.to_i % WINDOW)
    [ used <= limit, reset, remaining, limit ] # M15: nil (a full disk) is no count, and refuses nothing
  end
end
