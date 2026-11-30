# What breaks a rule (M12), and the sentence it is switched off with:
# deleting or retyping a field it names, deleting a select choice it
# compares with or sets, and deactivating the member it notifies or the
# member who made it. Each is called inside the transaction of the change
# (Field's before_destroy, Fields::Shape#retype and #update_choices,
# Member#deactivate), so a change rolled back breaks nothing. The warnings
# before a change name the rules first (names).
module Rules::Breaks
  module_function

  # The rules on field's table that name it.
  def naming(field)
    Rule.where(table_id: field.table_id).to_a.select { it.field_keys.include?(field.key) }
  end

  # "Paid when done", for the warning before a delete or a retype, as the
  # reader (access) may read each rule.
  def names(field, access) = naming(field).map { it.label(access: access) }

  def field_deleted(field)
    switch_off(naming(field), "Switched off: the field #{field.name} was deleted, and this rule used it. Change the rule and it switches on again.")
  end

  def field_retyped(field, from:)
    return if from == field.type

    switch_off(naming(field), "Switched off: #{field.name} changed from #{label(from)} to #{label(field.type)}, " \
      "so what this rule says about it may no longer fit. Change the rule and it switches on again.")
  end

  # removed: the choices ({ id, name }) taken out of field.
  def choices_removed(field, removed)
    return if removed.empty?

    ids = removed.map { it["id"] }
    rules = naming(field).select { |rule| (choice_ids(rule, field) & ids).any? }
    rules.each do |rule|
      name = removed.find { (choice_ids(rule, field) & [ it["id"] ]).any? }["name"]
      switch_off([ rule ], "Switched off: the choice #{name} of #{field.name} was deleted, and this rule used it. Change the rule and it switches on again.")
    end
  end

  # Every rule that names member anywhere: whom it notifies, who made it, a
  # person it sets a field to or compares a field with.
  def member_deactivated(member)
    Rule.switched_on.find_each do |rule|
      next unless rule.member_ids.include?(member.id)

      rule.switch_off!("Switched off: #{member.label}, #{member_role(rule, member)}, was deactivated. #{member_remedy(rule, member)}")
    end
  end

  def member_role(rule, member)
    if rule.action == "notify" && rule.action_settings["member"] == member.id then "whom it notifies"
    elsif rule.created_by_id == member.id then "who made it"
    else "whom it names"
    end
  end

  def member_remedy(rule, member)
    return "Save its settings to make it yours and it switches on again." if member_role(rule, member) == "who made it"

    "Choose another member and it switches on again."
  end

  def switch_off(rules, reason)
    rules.select(&:enabled?).each { it.switch_off!(reason) }
  end

  def choice_ids(rule, field)
    ids = []
    ids += Array(rule.trigger_settings["value"]) if rule.trigger_settings["field"] == field.key
    ids << rule.action_settings["value"] if rule.action == "set_field" && rule.action_settings["field"] == field.key
    ids.compact
  end

  def label(type) = Field.type_class(type)&.label&.downcase || type.to_s
end
