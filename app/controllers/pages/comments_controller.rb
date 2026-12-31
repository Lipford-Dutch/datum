# Comments on a page, through Comments::Write. Any member who may view the
# page may post; the author edits; the author or an owner deletes. The panel
# gets Turbo Streams; a plain form post gets a redirect to the comment.
class Pages::CommentsController < ApplicationController
  include PageAccess

  before_action :set_page
  before_action :set_comment, except: :create

  def create
    result = writer.create(@page, params.expect(comment: [ :body ])[:body])
    if result.ok?
      respond_to do |format|
        format.html { redirect_to page_path(@page, anchor: helpers.dom_id(result.comment)) }
        format.turbo_stream { render "pages/comments/posted", locals: { comment: result.comment } }
      end
    else
      refuse result, form: "pages/comments/form", status: :unprocessable_entity
    end
  end

  # The comment on its own, for its frame: Cancel puts it back.
  def show
    respond_to { |format| format.html { render partial: "activity/comment", locals: { comment: @comment } } }
  end

  # The author's editor, in place of the comment.
  def edit
    raise ActiveRecord::RecordNotFound unless @comment.member_id == Current.member.id && !@comment.deleted?
  end

  def update
    result = writer.update(@comment, params.expect(comment: [ :body ])[:body])
    if result.ok?
      respond_to do |format|
        format.html { redirect_to page_path(@page, anchor: helpers.dom_id(result.comment)) }
        format.turbo_stream { render turbo_stream: turbo_stream.replace(result.comment, partial: "activity/comment", locals: { comment: result.comment }) }
      end
    else
      refuse result, form: "pages/comments/edit_form", status: :unprocessable_entity
    end
  end

  def destroy
    result = writer.delete(@comment)
    respond_to do |format|
      format.html { redirect_to page_path(@page, anchor: helpers.dom_id(result.comment)), notice: "The comment was deleted." }
      format.turbo_stream { render turbo_stream: turbo_stream.replace(result.comment, partial: "activity/comment", locals: { comment: result.comment }) }
    end
  end

  private
    def set_page
      @page = find_page(:view, params[:page_id])
    end

    def set_comment
      @comment = @page.comments.find(params[:id])
    end

    def writer = Comments::Write.new(Current.member)

    # The form again, with the member's text kept and the problem said.
    def refuse(result, form:, status:)
      respond_to do |format|
        format.html { redirect_to page_path(@page, anchor: "activity"), alert: result.problems.to_sentence }
        format.turbo_stream do
          render turbo_stream: turbo_stream.replace(form == "pages/comments/form" ? "comment_form_#{@page.id}" : result.comment,
            partial: form, locals: { page: @page, comment: result.comment, problems: result.problems }), status: status
        end
      end
    end
end
