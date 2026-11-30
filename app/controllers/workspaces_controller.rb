# The workspace's settings: owners only, from the members page. A week start
# that is not one day of the week is refused with a sentence.
class WorkspacesController < ApplicationController
  require_role :owner

  def update
    workspace = Workspace.current
    given = plain(params[:workspace])
    day = given["week_start"] if given.is_a?(Hash)
    saved = (day.is_a?(String) || day.is_a?(Integer)) && workspace.update(week_start: day)
    problem = saved ? nil : workspace.errors.full_messages.to_sentence.presence || "Week start must be a day of the week"
    respond_to do |format|
      format.html { saved ? redirect_to(members_path, notice: "Weeks now start on #{Workspace::DAYS[workspace.week_start]}.") : redirect_to(members_path, alert: problem) }
      format.json { saved ? render(json: { week_start: workspace.week_start }) : render(json: { errors: [ "#{problem}." ] }, status: :unprocessable_entity) }
    end
  end
end
