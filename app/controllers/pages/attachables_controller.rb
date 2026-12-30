# Whether what a signed id names could be saved in this page's body, or in a
# comment on it (?comment=new, or the id of the one being edited): what the
# save itself would say. The editor asks when a file, a mention or a view is
# pasted (outside_files.js). The answer is yes or no and never why, so a
# signed id tells nobody whether what it names exists.
class Pages::AttachablesController < ApplicationController
  include PageAccess

  def show
    render json: { savable: params[:comment].present? ? savable_in_comment? : savable_in_body? }
  end

  private
    def savable_in_body?
      Page::Body::Attachments.savable?(find_page(:edit, params[:page_id]), params[:sgid].to_s, session: Current.session)
    end

    def savable_in_comment?
      page = find_page(:view, params[:page_id])
      Comments::Write.new(Current.member).takes?(page, params[:sgid].to_s, comment: page.comments.find_by(id: params[:comment]))
    end
end
