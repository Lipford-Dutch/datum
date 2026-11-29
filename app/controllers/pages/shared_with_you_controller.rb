# "Shared with you" in the sidebar: the pages a member may see under a page
# they may not, which the tree cannot reach. BRANCH_SIZE at most.
class Pages::SharedWithYouController < ApplicationController
  include PageAccess

  def index
    @pages = access.outside_tree.limit(Page::BRANCH_SIZE).to_a
    render layout: false
  end
end
