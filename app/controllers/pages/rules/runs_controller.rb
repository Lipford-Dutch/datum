# "Run now on a row" (M12): a rule's action for one row of its table, in the
# request, whatever the trigger, to try the rule. The row is named by its
# title (or id), among the rows the member may see.
class Pages::Rules::RunsController < ApplicationController
  include PageAccess

  def create
    table = find_table(:edit, params[:page_id])
    rule = Rule.find_by!(id: params[:rule_id], table_id: table.id)
    row = find_named_row(table, params[:row].to_s.strip)
    return redirect_to(page_rule_path(table, rule), alert: "#{table.name} has no row called #{params[:row].to_s.strip.truncate(40)}.") unless row

    run = Rules::Edit.new(Current.member, table).run_now(rule, row)
    message = "#{run.state == "ran" ? "Ran" : run.state.capitalize} on #{row.name}: #{run.message}"
    redirect_to page_rule_path(table, rule), run.state == "failed" ? { alert: message } : { notice: message }
  end

  private
    def find_named_row(table, text)
      return if text.empty?

      rows = access.rows_of(table)
      (rows.find_by(id: text) if text.match?(/\A\d+\z/)) || rows.where("lower(title) = lower(?)", text).order(:position, :id).first
    end
end
