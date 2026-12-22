# A table's views. Showing one is the table page with that view's grid (its
# own URL); JSON gives the view and the table's fields, which the grid reads
# again when either changes. Adding, changing and deleting go through
# Views::Edit; forms get a redirect, JSON the view or 422 with sentences.
class Pages::ViewsController < ApplicationController
  include PageAccess
  include TablePage

  before_action :set_table
  before_action :set_view, only: %i[ show update destroy ]

  def show
    respond_to do |format|
      format.html { show_table(@table, @view) }
      format.json { render json: { view: view_json(@view), fields: shown.fields(@table.fields.to_a) } }
    end
  end

  # layout (or view[layout]): one of View::LAYOUTS (a grid when none is given).
  def create
    respond edit.create(settings.reverse_merge("layout" => params[:layout].presence).compact), :created
  end

  # confirm_public: the member confirmed a change anyone with the view's
  # public link will see (#129); the grid asks, then sends it.
  def update
    respond Views::Edit.new(Current.member, @table, confirm_public: params[:confirm_public].to_s == "true").update(@view, settings), :ok
  end

  def destroy
    result = edit.delete(@view)
    respond_to do |format|
      format.html do
        if result.ok?
          redirect_to page_path(@table), notice: "#{@view.name} is deleted."
        else
          redirect_to page_view_path(@table, @view), alert: result.problems.to_sentence
        end
      end
      format.json { result.ok? ? head(:no_content) : render(json: { errors: result.problems }, status: :unprocessable_entity) }
    end
  end

  private
    # What this member may be sent of the table's fields and views (M6).
    def shown = @shown ||= Computed::Shown.new(access)

    # A view as the grid reads it, and whether it has a live public link
    # (#103: "Save for everyone" asks first when it has).
    def view_json(view) = shown.view(view).merge(public_link: access.allow?(:edit, @table) && view.live_link.present?)

    def set_table
      @table = find_table(action_name == "show" ? :view : :edit, params[:page_id])
    end

    def set_view
      @view = @table.views.find(params[:id])
    end

    def edit = Views::Edit.new(Current.member, @table)

    # The settings as sent; anything that is not an object changes nothing.
    def settings
      given = plain(params[:view])
      given.is_a?(Hash) ? given : {}
    end

    def respond(result, status)
      respond_to do |format|
        format.html do
          # settings: the form settings stay open after a change made there.
          if result.ok?
            redirect_to page_view_path(@table, result.view, settings: params[:settings].presence), notice: result.notices.join(" ").presence
          else
            redirect_to(@view ? page_view_path(@table, @view, settings: params[:settings].presence) : page_path(@table), alert: result.problems.to_sentence)
          end
        end
        format.json do
          if result.ok?
            render json: { view: view_json(result.view), notices: result.notices }, status: status
          else
            render json: { errors: result.problems, confirm_public: result.unconfirmed }, status: :unprocessable_entity
          end
        end
      end
    end
end
