# Making and changing a table's rules (M12): add, change, switch on and
# off, turn held webhook calls back on, delete, and "Run now on a row". Only
# members who may edit the table
# (Access, asked inside an IMMEDIATE transaction read uncached, like
# Fields::Shape); anyone else gets Access::Denied, which controllers answer
# with 404. Settings are checked by Rules::Settings.
class Rules::Edit
  # conflict: the rule changed since the member opened its form.
  Result = Data.define(:rule, :problems, :secret, :conflict) do
    def initialize(rule:, problems:, secret: nil, conflict: false)
      super
    end

    def ok? = problems.empty?
  end

  MAXIMUM = 100 # rules on one table
  OWNER_RESUMES = "Only an owner can turn calls back on for a rule that may reach private addresses.".freeze

  attr_reader :member, :table

  def initialize(member, table)
    raise ArgumentError, "not a table" unless table&.table?

    @member = member
    @table = table
    @access = Access.new(member)
  end

  # A webhook rule gets its own signing secret, shown once (the result's secret).
  def create(given)
    addresses = addresses_for(given)
    in_transaction do
      next Result.new(rule: nil, problems: [ "A table can have at most #{MAXIMUM} rules." ]) if Rule.where(table_id: table.id).count >= MAXIMUM

      settings = Rules::Settings.new(table, member, given, addresses: addresses)
      attributes = settings.attributes or next Result.new(rule: nil, problems: settings.problems)

      rule = Rule.new(table: table, created_by: member, watch_from: Time.current, **attributes)
      secret = rule.secret = Webhooks::Secrets.generate(format: rule.action_settings["signing_format"] || "datum") if rule.action == "webhook"
      rule.save!
      Result.new(rule: rule, problems: [], secret: secret)
    end
  end

  # Changing a rule's settings switches it on again, since what broke it
  # (a deleted field, say) has been chosen anew; a date rule watches from
  # now. The member who saves it becomes its maker: it acts with their access.
  # given's version (Rule#version, as the form was opened) must still be the
  # rule's, so a save never overwrites someone else's newer change unseen.
  # Webhook calls held since a restore stay held, whatever is saved.
  def update(rule, given)
    addresses = addresses_for(given, rule)
    in_transaction do
      rule = own(rule)
      version = given.to_h.stringify_keys["version"].to_s
      if version.present? && version != rule.version
        next Result.new(rule: rule, conflict: true,
          problems: [ "Someone changed this rule since you opened it (it may have been switched off). Your settings are below: save them again to keep them." ])
      end

      settings = Rules::Settings.new(table, member, given, rule: rule, addresses: addresses)
      attributes = settings.attributes or next Result.new(rule: rule, problems: settings.problems)

      attributes[:action_settings]["calls_held"] = true if rule.action_settings["calls_held"]
      signing_format = attributes[:action_settings]["signing_format"] || "datum"
      signing_upgraded = signing_format == "standard" && rule.action_settings["signing_format"] != "standard"
      secret = rule.secret = Webhooks::Secrets.generate(format: signing_format) if attributes[:action] == "webhook" && (rule.secret_ciphertext.blank? || signing_upgraded)
      rule.update!(**attributes, created_by: member, enabled: true, disabled_reason: nil, failures_in_a_row: 0, watch_from: Time.current)
      Result.new(rule: rule, problems: [], secret: secret)
    end
  end

  def switch_on(rule)
    in_transaction do
      rule = own(rule)
      next Result.new(rule: rule, problems: rule.problems_now) if rule.problems_now.any?

      rule.switch_on!
      Result.new(rule: rule, problems: [])
    end
  end

  def switch_off(rule)
    in_transaction do
      rule = own(rule)
      rule.switch_off!("Switched off by #{member.label}.")
      Result.new(rule: rule, problems: [])
    end
  end

  # "Turn calls back on": ends the hold a restore put on its webhook calls
  # (Rule#calls_held?). Nothing held is sent; the next run calls again.
  def resume_calls(rule)
    in_transaction do
      rule = own(rule)
      next Result.new(rule: rule, problems: [ OWNER_RESUMES ]) unless rule.calls_resumable_by?(member)

      rule.update!(action_settings: rule.action_settings.except("calls_held"))
      Result.new(rule: rule, problems: [])
    end
  end

  def destroy(rule)
    in_transaction do
      own(rule).destroy!
      Result.new(rule: rule, problems: [])
    end
  end

  # Runs the rule's action for row now, whatever its trigger and whether it
  # is on: the way to try a rule. Answers the run.
  def run_now(rule, row)
    rule = in_transaction { own(rule) }
    raise Access::Denied, "not a row of #{table.name}" unless row&.row? && row.parent_id == table.id && @access.allow?(:edit, row)

    run = RuleRun.create!(rule: rule, row: row, depth: 1, manual: true, state: "running")
    Rules::Runner.new(rule).call([ run ])
    run.reload
  end

  private
    # Where a webhook rule would send, looked up before the transaction and
    # only for a member who may change the rules.
    def addresses_for(given, rule = nil)
      check_allowed!
      Rules::Settings.new(table, member, given, rule: rule && own(rule)).addresses
    end

    def check_allowed!
      raise Access::Denied, "#{member&.name || "Nobody"} may not change the rules of #{table.name}" unless @access.allow?(:edit, table)
    end

    def own(rule)
      found = Rule.find_by(id: rule.id, table_id: table.id)
      raise Access::Denied, "not a rule of #{table.name}" unless found

      found
    end

    def in_transaction
      Rule.transaction do
        Rule.uncached do
          table.reload
          check_allowed!
          yield
        end
      end
    end
end
