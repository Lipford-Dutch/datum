# A form's public link: switching it on (or making a new one, which stops
# the old) and off. The link is shown once, right after it is made; only
# its digest is kept.
class Pages::Views::FormLinksController < ApplicationController
  include PageAccess

  before_action :set_view

  def create
    token = Views::Edit.new(Current.member, @table).switch_on_form_link(@view)
    raise ActiveRecord::RecordNotFound unless token

    flash[:link] = public_form_url(token: token)
    flash[:link_label] = "The public link to the form #{@view.name} is on."
    redirect_to page_view_path(@table, @view, anchor: "form-link")
  end

  def destroy
    Views::Edit.new(Current.member, @table).switch_off_form_link(@view)
    redirect_to page_view_path(@table, @view, settings: 1, anchor: "form-link"),
      notice: "The public link to the form #{@view.name} is off. It no longer opens anything."
  end

  private
    def set_view
      @table = find_table(:edit, params[:page_id])
      @view = @table.views.find(params[:view_id])
    end
end
