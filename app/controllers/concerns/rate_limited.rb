# Rate limits for the forms a stranger can post to. Each form gets two: one
# per client address, and one per thing being tried (an email, a link), so
# rotating X-Forwarded-For does not get round it. The second one can hold
# off a real member for a few minutes; that is the price of the first.
module RateLimited
  extend ActiveSupport::Concern

  TRIES = 10
  WITHIN = 3.minutes

  class_methods do
    # by: what the second limit counts per; returns a string from the request.
    def limit_tries(only:, by:, redirect:)
      refuse = -> { redirect_to instance_exec(&redirect), alert: "Too many attempts. Try again in a few minutes." }
      rate_limit to: TRIES, within: WITHIN, only: only, with: refuse, name: "address", store: DiskFull.cache
      rate_limit to: TRIES, within: WITHIN, only: only, with: refuse, name: "target", by: by, store: DiskFull.cache
    end
  end
end
