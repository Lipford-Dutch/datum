# "Turn calls back on": ends the hold a restore put on a rule's webhook calls,
# for members who may edit its table (Rules::Edit#resume_calls).
class Pages::Rules::HoldsController < ApplicationController
  include PageAccess

  def destroy
    table = find_table(:edit, params[:page_id])
    rule = Rule.find_by!(id: params[:rule_id], table_id: table.id)
    result = Rules::Edit.new(Current.member, table).resume_calls(rule)
    if result.ok?
      redirect_to page_rule_path(table, rule), notice: "The rule's webhook calls are back on."
    else
      redirect_to page_rule_path(table, rule), alert: result.problems.to_sentence
    end
  end
end
