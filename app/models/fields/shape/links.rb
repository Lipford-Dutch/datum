# Part of Fields::Shape: a link field and its partner. Making a link field
# makes its partner on the linked table (the same links seen from there),
# named after this table where everyone who sees it there may view this
# table (partner_name); renaming one leaves the other alone; deleting one
# deletes both. Both tables' fields change, so the member must be able to
# change both.
module Fields::Shape::Links
  private
    # How tables and fields of other tables are named to this member.
    def names = @names ||= Computed::Sources.new(access)

    # The table a new link field links to, which the member may change.
    def link_target!(field)
      target = field.value_type.target
      # One sentence whether the id names no table or one hidden from the
      # member, so ids cannot be walked to learn names.
      raise Field::Type::Invalid, "#{field.name} needs a table you can change to link to." unless target && access.allow?(:view, target)
      unless access.allow?(:edit, target)
        raise Field::Type::Invalid, "You cannot change the fields of #{target.name}, so #{field.name} cannot link to it."
      end
      target
    end

    def add_partner(field, target)
      target.reload
      partner = target.fields.create!(name: free_name(target, partner_name(field, target)), type: "link",
        position: (Field.where(table_id: target.id).maximum(:position) || -1) + 1,
        options: { "table" => table.id, "partner" => field.id, "many" => true })
      field.update!(options: field.options.merge("partner" => partner.id))
      notice(Sharing.hide_in_shared_views(partner))
      log(partner, nil, partner.definition, on: target)
      signal_fields(target) unless target.id == table.id
      partner
    end

    PLAIN_NAME = "Linked rows".freeze

    # A field has one name for all its readers, so a table some of the
    # target's readers may not view does not give the partner its title
    # (#144): it gets a name that is true for every reader.
    def partner_name(field, target)
      return "#{field.name} (from)" if target.id == table.id

      Access.as_open_as?(table, target) ? table.name : PLAIN_NAME
    end

    # A name the table does not have yet: base, then "base 2", "base 3"...
    def free_name(target, base)
      taken = Field.where(table_id: target.id).pluck(:name).map(&:downcase)
      base = base.truncate(Field::NAME_MAXIMUM - 4, omission: "")
      return base unless taken.include?(base.downcase)

      (2..).lazy.map { "#{base} #{it}" }.find { !taken.include?(it.downcase) }
    end

    # The partner that goes with field, once the member may change its table.
    def delete_partner_of!(field)
      partner = field.link? ? field.value_type.partner : nil
      return unless partner

      other = partner.table
      raise Access::Denied, "You cannot change the fields of #{names.table_name(other)}, where #{field.name}'s partner is, " \
        "so it cannot be deleted." unless access.allow?(:edit, other)
      partner
    end

    def remove_partner(partner)
      other = partner.table
      writer.remove_field(other, partner)
      log(partner, partner.definition, nil, on: other)
      partner.destroy!
      fit_views(other, names: { partner.key => partner.name })
      signal_fields(other) unless other.id == table.id
    end

    # Changing to one row only is refused while a row links to several.
    def check_single!(field, options)
      return if options["many"] != false || field.value_type.many?
      return unless Link.where(field_id: field.id).group(:from_id).having("COUNT(*) > 1").exists?

      raise Field::Type::Invalid, "Some rows link to more than one row of #{names.table_name(field.value_type.target)}. " \
        "Remove the extra links first, then allow one row only."
    end
end
