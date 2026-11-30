# Changing a table's views: adding, changing the settings of, duplicating,
# reordering and deleting them. Each change asks Access whether the member
# may edit the table (a viewer may not), inside one transaction that reads
# uncached, and sends a small signal on the table's stream so open grids of
# that view reload its settings. A table always keeps one view.
class Views::Edit
  Result = Data.define(:view, :problems) do
    def ok? = problems.empty?
  end

  MAXIMUM = 100 # views in one table

  attr_reader :member, :table

  def initialize(member, table)
    raise ArgumentError, "not a table" unless table&.table?

    @member = member
    @table = table
  end

  # settings: any of View::SETTINGS, merged as View#apply says; a name is
  # made up when none is given. settings["layout"]: one of View::LAYOUTS
  # (a grid when none is given), fixed for good.
  def create(settings = {})
    settings = settings.to_h.stringify_keys
    layout = settings.delete("layout").presence || "grid"
    in_transaction do
      next refused(nil, [ "A table can have at most #{MAXIMUM} views." ]) if table.views.count >= MAXIMUM

      label = View::Layouts::ALL[layout.to_s]&.label || "View"
      view = table.views.new(name: "#{label} #{table.views.count + 1}", layout: layout.to_s, position: next_position)
      save(view, settings)
    end
  end

  def update(view, settings)
    in_transaction { save(view.reload, settings) }
  end

  # A copy with every setting, placed just after the view.
  def duplicate(view)
    in_transaction do
      next refused(view, [ "A table can have at most #{MAXIMUM} views." ]) if table.views.count >= MAXIMUM

      copy = table.views.new(view.reload.settings.merge("name" => "Copy of #{view.name}".truncate(View::NAME_MAXIMUM),
        "layout" => view.layout, "form_settings" => view.form_settings)) # a copy of a form has no public link
      place(copy, after: view)
      save(copy, {})
    end
  end

  # Puts view just before the view before (nil: last).
  def move(view, before: nil)
    in_transaction do
      others = table.views.reload.reject { it.id == view.id }
      others.insert(others.index { it.id == before&.id } || others.size, view)
      renumber(others)
      done(view.reload)
    end
  end

  # Switches a form's public link on, or makes a new one in place of the old,
  # which stops working. Answers the token, readable this once (nil when the
  # view is not a form); only its digest is kept.
  def switch_on_form_link(view)
    in_transaction do
      view.reload
      next unless view.form?

      token = SecureRandom.urlsafe_base64(32)
      view.update!(form_token_digest: Share.digest(token))
      done(view)
      token
    end
  end

  # Switches a form's public link off: it answers 404 from now on.
  def switch_off_form_link(view)
    in_transaction do
      view.reload.update!(form_token_digest: nil)
      done(view)
    end
  end

  def delete(view)
    in_transaction do
      next refused(view, [ "A table always keeps one view, so its last view cannot be deleted." ]) if table.views.count <= 1

      view.destroy!
      done(view)
    end
  end

  private
    def allow!
      raise Access::Denied, "#{member&.name || "Nobody"} may not change the views of #{table.name}" unless Access.new(member).allow?(:edit, table)
    end

    # One IMMEDIATE transaction, read uncached, that first asks Access about
    # the table as it is now.
    def in_transaction
      View.transaction do
        View.uncached do
          table.reload
          allow!
          yield
        end
      end
    end

    def save(view, settings)
      view.table = table
      before = reader_problems(view)
      view.apply(settings)
      added = reader_problems(view) - before
      return refused(view, added) if added.any?
      return refused(view, view.errors.full_messages.map { it.end_with?(".") ? it : "#{it}." }) unless view.save

      done(view)
    end

    # M6: what this member may not filter, sort or group by (a field derived
    # from a table they may not view). Only what a change adds is refused, so
    # they can still rename a view someone else set up that way.
    def reader_problems(view)
      Rows::Query.new(table, member: member, filters: view.filters, sorts: view.sorts, group_by: view.group_by).problems
        .grep(/\AYou cannot /)
    end

    def done(view)
      payload = { event: :view, row: nil, changed: {}, by: member.id, view: view.id }
      stream = Rows::Write.stream(table)
      ActiveRecord.after_all_transactions_commit { ActionCable.server.broadcast(stream, payload) }
      Result.new(view: view, problems: [])
    end

    def refused(view, problems)
      view&.restore_attributes if view&.persisted?
      Result.new(view: view, problems: problems)
    end

    def next_position = (table.views.maximum(:position) || -1) + 1

    def place(copy, after:)
      list = table.views.reload.to_a
      list.insert(list.index(after) + 1, copy)
      renumber(list)
      copy.position = list.index(copy)
    end

    def renumber(list)
      list.each_with_index { |view, position| view.update_column(:position, position) if view.persisted? && view.position != position }
      # (a new view in the list takes its place when it is saved)
    end
end
