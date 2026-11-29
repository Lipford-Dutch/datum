# A page's public link: making one (replacing any before it) and switching
# it off. The link is shown once, right after it is made; only its digest
# is kept.
class Pages::PublicLinksController < ApplicationController
  include PageAccess

  before_action :set_page

  def create
    link = Sharing.new(Current.member, @page).create_link
    flash[:link] = public_link_page_url(token: link.token)
    flash[:link_label] = "The public link to #{@page.name} is on."
    redirect_to page_sharing_path(@page)
  rescue Sharing::Refused => refused
    redirect_to page_sharing_path(@page), alert: refused.message
  end

  def destroy
    Sharing.new(Current.member, @page).switch_off_link
    redirect_to page_sharing_path(@page), notice: "The public link to #{@page.name} is off. It no longer opens anything."
  end

  private
    def set_page
      @page = find_page(:edit, params[:page_id])
    end
end
