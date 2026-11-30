# Switching a rule on or off (M12), for members who may edit its table.
# Switching on is refused, with the sentence, while what broke it is still broken.
class Pages::Rules::SwitchesController < ApplicationController
  include PageAccess

  def update
    table = find_table(:edit, params[:page_id])
    rule = Rule.find_by!(id: params[:rule_id], table_id: table.id)
    edit = Rules::Edit.new(Current.member, table)
    result = params[:switch] == "on" ? edit.switch_on(rule) : edit.switch_off(rule)
    if result.ok?
      redirect_to page_rule_path(table, rule), notice: params[:switch] == "on" ? "The rule is on." : "The rule is off."
    else
      redirect_to page_rule_path(table, rule), alert: result.problems.to_sentence
    end
  end
end
