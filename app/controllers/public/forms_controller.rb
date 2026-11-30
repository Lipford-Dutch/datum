# A form through its public link, to anyone holding it, signed out: the form
# and nothing else (no sidebar, no member names, no other data), and sending
# it. The token is ?token=; a switched-off, regenerated or unknown link
# answers 404, and so does a form whose table went to the trash or is
# restricted (Access, asked as the form). Rows are added by the form, not a
# member (Forms::Submission, Rows::Write).
#
# CSRF: sending needs no session, so this one action skips Rails' token
# check, and nothing else does. It is safe because the request is acted on
# as the form, never as whoever's browser sent it: no session or cookie is
# read, and the token in the URL is what grants anything. A forged post
# from another site can do only what anyone holding the link can do by
# posting it themselves. Every member endpoint keeps its CSRF check.
#
# Abuse: on top of the public link limits (Public::BaseController), every
# attempt to send counts against its address; only rows actually added
# count against the form, so a stranger sending junk, refused values or the
# honeypot cannot use up a form's limit (many addresses sending real rows
# can: that is what the limit is for). A request body over the size limit
# is refused before Rails reads it (Datum::PublicFormLimit); robots filling
# the honeypot are thanked and ignored; files are off unless the form takes
# them, and never shown back.
class Public::FormsController < Public::BaseController
  SENDS_BY_ADDRESS = 10 # attempts to send from one address in SENDS_WITHIN
  ROWS_BY_FORM = 100    # rows one form adds in SENDS_WITHIN
  SENDS_WITHIN = 10.minutes

  layout "public"

  skip_forgery_protection only: :create
  rate_limit to: SENDS_BY_ADDRESS, within: SENDS_WITHIN, only: :create, name: "form_address", with: -> { refuse_sends }, store: DiskFull.cache
  before_action :html_only, :set_form
  before_action :refuse_full_form, only: :create

  def show
    @sent = params[:sent].present?
  end

  def create
    @values = plain(params[:values])
    result = Forms::Submission.new(@form, member: nil).call(@values, params[Forms::Submission::HONEYPOT])
    if result.ok?
      count_row if result.row
      redirect_to public_form_path(token: params[:token], sent: 1), status: :see_other
    else
      @values = {} unless @values.is_a?(Hash)
      @problems, @base = result.problems, result.base
      render :show, status: :unprocessable_entity
    end
  end

  private
    def access
      @access ||= Access.new(nil, form: View.find_form(params[:token]))
    end

    # The form, while its link is on and its table takes rows from it.
    def set_form
      @form = access.form
      raise ActiveRecord::RecordNotFound unless access.allow?(:edit, @form&.table) && @form
    end

    def html_only
      raise ActiveRecord::RecordNotFound unless request.format.html? || request.format == Mime::ALL
    end

    # Rows added through this form in the current window, counted in the
    # cache as the rate limits are. Two sends at the very end of a window can
    # each pass the check; the limit is a brake, not an exact count.
    def rows_key = "public-form-rows:#{@form.id}"

    def refuse_full_form
      refuse_sends if DiskFull.cache.read(rows_key, raw: true).to_i >= ROWS_BY_FORM
    end

    def count_row
      DiskFull.cache.increment(rows_key, 1, expires_in: SENDS_WITHIN)
    end

    def refuse_sends
      render plain: "Too many forms sent. Try again in a few minutes.", status: :too_many_requests
    end
end
