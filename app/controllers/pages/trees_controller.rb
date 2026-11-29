# The top of the sidebar: its heading, the add button, the tree with its top
# level (loaded as a branch) and the link to the trash.
class Pages::TreesController < ApplicationController
  include PageAccess

  def show
    raise ActiveRecord::RecordNotFound unless access.allow?(:view, nil)

    render layout: false
  end
end
