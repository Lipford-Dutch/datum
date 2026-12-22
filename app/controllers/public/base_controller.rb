# What a public link shows, to anyone holding it, signed out: read only, no
# sidebar, no member names, no editing controls. The token is ?token=; a
# switched-off or unknown link answers 404, as does anything the link does
# not reach. Every request is rate limited per address and, separately, per
# link, so rotating X-Forwarded-For does not get round it. Access is asked
# as the link (Access.new(nil, link:)), even when a member is signed in.
class Public::BaseController < ApplicationController
  include PageAccess

  BY_ADDRESS = 300 # requests a minute from one address
  BY_LINK = 600    # requests a minute through one link

  allow_unauthenticated_access
  rate_limit to: BY_ADDRESS, within: 1.minute, name: "address", with: -> { refuse_too_many }, store: DiskFull.cache
  rate_limit to: BY_LINK, within: 1.minute, name: "link", by: -> { Share.digest(params[:token]) }, with: -> { refuse_too_many }, store: DiskFull.cache
  before_action :private_headers

  private
    def access
      @access ||= Access.new(nil, link: Share.find_link(params[:token]))
    end

    def link = access.link

    # A page through a link is HTML and nothing else; any other format is
    # 404 (*/*, a plain client, gets the page).
    def html_only
      raise ActiveRecord::RecordNotFound unless request.format.html? || request.format == Mime::ALL
    end

    # Never indexed, and the token never leaves in a Referer header.
    def private_headers
      response.headers["X-Robots-Tag"] = "noindex, nofollow"
      response.headers["Referrer-Policy"] = "no-referrer"
    end

    # A link switched off, replaced or never made, or a page it does not
    # reach: the public layout's own page (B17), never the app's.
    def render_not_found
      return head(:not_found) if request.format.json?

      render "public/gone", status: :not_found, formats: :html, layout: "public"
    end

    def refuse_too_many
      render plain: "Too many requests through this link. Try again in a minute.", status: :too_many_requests
    end
end
