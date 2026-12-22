# Changing a table's views: adding, changing the settings of, duplicating,
# reordering and deleting them. Each change asks Access whether the member
# may edit the table (a viewer may not), inside one transaction that reads
# uncached, and sends a small signal on the table's stream so open grids of
# that view reload its settings. A table always keeps one view.
class Views::Edit
  # notices: what the change did to the view's public link (#103), as
  # sentences for the member. unconfirmed: refused only because the change
  # would show on the view's public link and was not confirmed (#129).
  Result = Data.define(:view, :problems, :notices, :unconfirmed) do
    def initialize(view:, problems:, notices: [], unconfirmed: false)
      super
    end

    def ok? = problems.empty?
  end

  PUBLIC_CHANGE = "This view has a public link: anyone with it will see this change."

  MAXIMUM = 100 # views in one table

  attr_reader :member, :table

  # confirm_public: the member was told that anyone with the view's public
  # link will see the change, and said yes (#129). Without it, update
  # refuses a change that would change what the view's live link shows (its
  # fields, or what its rows are chosen and placed by), changing nothing; one
  # that leaves the link as it is (a width, a new name) needs nothing.
  def initialize(member, table, confirm_public: false)
    raise ArgumentError, "not a table" unless table&.table?

    @member = member
    @table = table
    @confirm_public = confirm_public
  end

  # settings: any of View::SETTINGS, merged as View#apply says, and the
  # layout (grid unless given; fixed from then on). A name is made up when
  # none is given. A board without a field named groups by the table's first
  # single select; with new_field ({ name, choices }) it adds that single
  # select first, for a table that has none. A calendar without a date field
  # named takes the first.
  def create(settings = {})
    settings = settings.to_h.stringify_keys
    layout = settings.delete("layout").presence || "grid"
    new_field = settings.delete("new_field")
    in_transaction do
      next refused(nil, [ "A table can have at most #{MAXIMUM} views." ]) if table.views.count >= MAXIMUM
      next refused(nil, [ "#{layout.to_s.truncate(40).inspect} is not a view layout." ]) unless layout.in?(View::LAYOUTS)

      problems = add_board_field(new_field, settings) if layout == "board" && new_field.present?
      next refused(nil, problems) if problems&.any?

      label = View::Layouts::ALL[layout.to_s]&.label || "View"
      view = table.views.new(name: "#{label} #{table.views.count + 1}", layout: layout.to_s, position: next_position)
      save(view, Views::Defaults.new(table, layout.to_s).merge(settings))
    end
  end

  # A change the view's public link would show needs confirm_public (above).
  def update(view, settings)
    in_transaction { save(view.reload, settings, confirm_public: @confirm_public) }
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
      view.reload # a position the caller's copy already holds would not be written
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

    def save(view, settings, confirm_public: true)
      view.table = table
      before = reader_problems(view)
      view.apply(settings)
      added = reader_problems(view) - before
      return refused(view, added) if added.any?
      return refused(view, [ PUBLIC_CHANGE ], unconfirmed: true) unless confirm_public || !changes_public_link?(view)
      return refused(view, view.errors.full_messages.map { it.end_with?(".") ? it : "#{it}." }) unless view.save

      off = Sharing.switch_off_unshareable(view)
      Sharing.renew_view_guard(view) unless off # #103: the link shows the view as the member saved it
      done(view, notices: [ off ].compact)
    end

    # M6: what this member may not filter, sort or group by (a field derived
    # from a table they may not view). Only what a change adds is refused, so
    # they can still rename a view someone else set up that way.
    def reader_problems(view)
      Rows::Query.new(table, member: member, filters: view.filters, sorts: view.sorts, group_by: view.group_by).problems
        .grep(/\AYou cannot /)
    end

    def done(view, notices: [])
      payload = { event: :view, row: nil, changed: {}, by: member.id, view: view.id }
      stream = Rows::Write.stream(table)
      ActiveRecord.after_all_transactions_commit { ActionCable.server.broadcast(stream, payload) }
      Result.new(view: view, problems: [], notices: notices)
    end

    def refused(view, problems, unconfirmed: false)
      view&.restore_attributes if view&.persisted?
      Result.new(view: view, problems: problems, unconfirmed: unconfirmed)
    end

    # Whether saving view as applied would change what its live public link
    # shows: the fields it shows, or what its rows are chosen and placed by.
    # A change that makes it unshareable switches the link off instead
    # (Sharing.switch_off_unshareable), which shows nothing.
    def changes_public_link?(view)
      link = view.persisted? && view.live_link
      return false unless link
      return false if view.public_link_problem(Computed::Sources.new(Access.new(link.created_by)))

      guard = link.view_guard
      !(guard.is_a?(Hash) && view.link_guard(link.created_by)["fields"] == guard["fields"] && view.link_guard_matches?(guard))
    end

    # The single select a new board groups by, added through Fields::Shape.
    # Answers its problems; on success, settings group by it.
    def add_board_field(given, settings)
      given = given.is_a?(Hash) ? given.stringify_keys : {}
      choices = given["choices"].is_a?(String) ? given["choices"].split(",").map(&:strip).reject(&:empty?) : Array(given["choices"])
      result = Fields::Shape.new(member, table).add(name: given["name"].to_s, type: "single_select", options: { "choices" => choices })
      return result.problems unless result.ok?

      table.fields.reload
      settings["group_by"] = { "field" => result.field.key, "direction" => "asc" }
      []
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
