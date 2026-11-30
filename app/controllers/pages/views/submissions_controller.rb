# Sending a form as a member: any member who may edit the table, from the
# form's tab or a page that embeds it. The row is theirs in the change log.
# Sent, the form shows its message; refused, the form page answers 422 with
# each problem beside its field and what was typed kept (a form in a Turbo
# Frame takes its frame from that page).
class Pages::Views::SubmissionsController < ApplicationController
  include PageAccess
  include TablePage

  def create
    table = find_table(:edit, params[:page_id])
    view = table.views.find(params[:view_id])
    raise ActiveRecord::RecordNotFound unless view.form?

    values = plain(params[:values])
    result = Forms::Submission.new(view, member: Current.member).call(values)
    if result.ok?
      redirect_to page_view_path(table, view, sent: 1), status: :see_other
    else
      @form_values, @form_problems, @form_base = (values.is_a?(Hash) ? values : {}), result.problems, result.base
      show_table(table, view, status: :unprocessable_entity)
    end
  end
end
