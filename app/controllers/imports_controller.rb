# Importing a file into a new or existing table (M13): upload it (new, create), choose
# on the preview what the table gets (show, update), then start it
# (Imports::StartsController). An import is its member's own: anyone else
# gets 404. Where the table goes is asked of Access when the file is uploaded
# and again when the table is made (Import#start!). The rules live in Import;
# this only passes the choices on.
class ImportsController < ApplicationController
  include PageAccess
  include TextParams

  require_role :editor, only: %i[ new create ]
  skip_after_action :verify_access_checked, only: %i[ show update ] # set_import checks existing tables
  before_action :set_import, only: %i[ show update ]
  before_action :set_destination, only: %i[ new create ]

  def new
  end

  def create
    import = Import.upload(Current.member, parent: @parent, table: @table, file: params[:file])
    redirect_to import
  rescue Import::Refused => refused
    @problem = refused.message
    render :new, status: :unprocessable_entity
  end

  def show
    @import.read_again_if_lost
    if text_param(:frame) == "progress"
      render partial: "imports/progress", locals: { import: @import }
    else
      @problems = @import.preview? ? @import.problems : []
    end
  end

  # The preview's choices. Its text saves as it is typed (autosave, JSON),
  # its selects and boxes submit the form and draw it again (HTML).
  def update
    @problems = @import.change(plain(params[:import]) || {})
    respond_to do |format|
      format.html { redirect_to @import }
      format.json { render json: { problems: @problems } }
    end
  rescue Import::Refused => refused
    @problems = [ refused.message ]
    respond_to do |format|
      format.html { render :show, status: :unprocessable_entity }
      format.json { render json: { error: refused.message }, status: :unprocessable_entity }
    end
  end

  private
    def set_destination
      if params.key?(:table_id)
        @table = find_table(:edit, text_param(:table_id))
      else
        @parent = find_parent(:edit, text_param(:parent_id))
      end
    end

    def set_import
      @import = Import.find_by!(id: params[:id], member: Current.member)
      @import.check_destination!
    end
end
