# Home: the most recently edited pages the member may see, or a first-page
# prompt in an empty workspace.
class HomeController < ApplicationController
  include PageAccess

  RECENT = 10

  def show
    @pages = access.visible.recently_edited.limit(RECENT).to_a
    @can_add = access.allow?(:edit, nil)
  end
end
