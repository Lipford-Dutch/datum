# Adding a table: at the top level or inside a page, with its primary field.
class TablesController < ApplicationController
  include PageAccess

  def create
    parent = find_parent(:edit, params[:parent_id])
    table = Page.add_table(parent: parent, created_by: Current.member)
    redirect_to table
  rescue Page::Tree::InvalidMove => error
    redirect_to parent ? page_path(parent) : root_path, alert: "#{error.message}."
  end
end
