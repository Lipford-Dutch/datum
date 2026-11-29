# Who may see a page, for a member who may edit it: open or restricted to
# its own list, the members on the list that decides, and its public link.
# Changes go through Sharing; Access decides who gets in.
class Pages::SharingsController < ApplicationController
  include PageAccess

  before_action :set_page

  def show
    @sharing = Sharing.new(Current.member, @page)
    @members = Member.active.where.not(role: "owner").order(:name).to_a unless @page.row? # owners always get in
  end

  # restricted: "1" gives the page its own list, "0" opens it again.
  def update
    sharing = Sharing.new(Current.member, @page)
    if params[:restricted] == "1"
      links = Sharing.links_below(@page).to_a
      sharing.restrict(switch_off_links: params[:switch_off_links] == "1")
      redirect_to page_sharing_path(@page), notice: "#{@page.name} is restricted to the members below.#{links_said(links)}"
    else
      sharing.open
      redirect_to page_sharing_path(@page), notice: "#{@page.name} no longer has its own list."
    end
  rescue Sharing::Refused => refused
    redirect_to page_sharing_path(@page), alert: refused.message
  end

  private
    # What became of the public links at or under the page.
    def links_said(links)
      return "" if links.empty?

      on = Share.where(id: links.map(&:id)).switched_on.count
      on.zero? ? " Its public links are off." : " #{on} public #{"link".pluralize(on)} at or under it #{on == 1 ? "is" : "are"} still on."
    end

    def set_page
      @page = find_page(:edit, params[:page_id])
    end
end
