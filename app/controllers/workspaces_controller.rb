# The workspace's settings: owners only, on the Workspace screen of the
# account menu (#100). Each saves as it changes (setting_controller.js asks
# for JSON and shows the sentence); without JavaScript its Save button sends
# the form and the screen comes back with the sentence. A week start that is
# not one day of the week, or a time zone not on the list, is refused with a
# sentence. A new time zone works out the formulas that read the time again
# (Workspace#change_time_zone), and a public view link whose rows depend on
# the week or the zone is switched off, saying so (#103).
class WorkspacesController < ApplicationController
  require_role :owner

  def show
    @workspace = Workspace.current
  end

  def update
    workspace = Workspace.current
    given = plain(params[:workspace])
    given = {} unless given.is_a?(Hash)
    saved, notice = given.key?("time_zone") ? save_zone(workspace, given["time_zone"]) : save_week_start(workspace, given["week_start"])
    # #103: a view link whose rows depend on the week or the zone is switched off when they change.
    notice = [ notice, *Sharing.check_view_links(Current.member) ].join(" ") if saved
    problem = saved ? nil : workspace.errors.full_messages.to_sentence.presence || fallback_problem(given)
    respond_to do |format|
      format.html { saved ? redirect_to(workspace_path, notice: notice) : redirect_to(workspace_path, alert: problem) }
      format.json do
        if saved
          render json: { week_start: workspace.week_start, time_zone: workspace.zone_name, notice: notice }
        else
          render json: { errors: [ "#{problem}." ] }, status: :unprocessable_entity
        end
      end
    end
  end

  private
    def fallback_problem(given) = given.key?("time_zone") ? "Time zone must be a time zone from the list" : "Week start must be a day of the week"

    def save_week_start(workspace, day)
      saved = (day.is_a?(String) || day.is_a?(Integer)) && workspace.update(week_start: day)
      [ saved, ("Weeks now start on #{Workspace::DAYS[workspace.week_start]}." if saved) ]
    end

    def save_zone(workspace, name)
      return [ false, nil ] unless name.is_a?(String) && workspace.change_time_zone(name, by: Current.member)

      [ true, "The workspace's time zone is now #{workspace.zone_name}. Formulas that read today's date are worked out again." ]
    end
end
