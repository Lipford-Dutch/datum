# M12: "a date arrives" rules, checked every hour (config/recurring.yml):
# each rule on its own, so one that fails never stops the rest.
class RuleDatesJob < ApplicationJob
  queue_as :default

  def perform
    Rule.switched_on.where(trigger: "date").find_each do |rule|
      Rules::Dates.new(rule).check
    rescue StandardError => error
      Rails.logger.error("Rule #{rule.id}'s dates could not be checked: #{error.class}: #{error.message}")
    end
  end
end
