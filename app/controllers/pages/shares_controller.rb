# The members on a restricted page's own list: adding one at a level,
# changing their level, and taking them off. Through Sharing.
class Pages::SharesController < ApplicationController
  include PageAccess

  before_action :set_page

  def create
    someone = Member.active.find_by(id: params[:member_id])
    Sharing.new(Current.member, @page).add(someone, params[:level])
    redirect_to page_sharing_path(@page), notice: "#{someone.name} can #{params[:level]} #{@page.name}."
  rescue Sharing::Refused => refused
    redirect_to page_sharing_path(@page), alert: refused.message
  end

  def update
    share = @page.shares.for_members.find(params[:id])
    Sharing.new(Current.member, @page).add(share.member, params[:level])
    redirect_to page_sharing_path(@page), notice: "#{share.member.name} can #{params[:level]} #{@page.name}."
  rescue Sharing::Refused => refused
    redirect_to page_sharing_path(@page), alert: refused.message
  end

  def destroy
    share = @page.shares.for_members.find(params[:id])
    Sharing.new(Current.member, @page).remove(share.member)
    redirect_to page_sharing_path(@page), notice: "#{share.member.name} no longer has access to #{@page.name}."
  rescue Sharing::Refused => refused
    redirect_to page_sharing_path(@page), alert: refused.message
  end

  private
    def set_page
      @page = find_page(:edit, params[:page_id])
    end
end
