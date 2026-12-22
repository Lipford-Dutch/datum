# A view's public link (#103): making one (replacing the view's live one)
# and switching it off, for members who may edit the table. The link is
# shown once, right after it is made, on the table's share page; only its
# digest is kept. A form has its own link (FormLinksController).
class Pages::Views::PublicLinksController < ApplicationController
  include PageAccess

  before_action :set_view

  # restore: switch the link datum switched off back on, at the same address.
  def create
    if params[:restore].present?
      Sharing.new(Current.member, @table).restore_view_link(@view)
      return redirect_to back, notice: "The public link to the view #{@view.name} is on again, at the same address."
    end

    link = Sharing.new(Current.member, @table).create_view_link(@view)
    flash[:link] = public_view_url(@view, token: link.token)
    flash[:link_label] = "The public link to the view #{@view.name} is on."
    redirect_to back
  rescue Sharing::Refused => refused
    redirect_to back, alert: refused.message
  end

  # dismiss: the member has read why datum switched the link off; forget it.
  def destroy
    if params[:dismiss].present?
      Sharing.new(Current.member, @table).dismiss_view_link_notice(@view)
      return redirect_to page_view_path(@table, @view)
    end

    Sharing.new(Current.member, @table).switch_off_view_link(@view)
    redirect_to back, notice: "The public link to the view #{@view.name} is off. It no longer opens anything."
  end

  private
    def set_view
      @table = find_table(:edit, params[:page_id])
      @view = @table.views.find(params[:view_id])
      raise ActiveRecord::RecordNotFound if @view.form?
    end

    def back = page_sharing_path(@table, anchor: "public-links")
end
