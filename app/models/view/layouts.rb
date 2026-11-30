# The view layouts, one line each: what the layout is called, the partial
# that draws it on the table page, and the partial that draws it embedded in
# a page body (nil: the embed is a link to open the view). View::LAYOUTS is
# read from here. Add a layout with one line (M7 adds board and calendar).
module View::Layouts
  Layout = Data.define(:name, :label, :partial, :embed)

  ALL = [
    Layout.new(name: "grid", label: "Grid", partial: "tables/grid", embed: "embeds/grid"),
    Layout.new(name: "form", label: "Form", partial: "forms/view", embed: "embeds/form"),
    # M7. No embed partial yet: an embedded board or calendar is a link to it.
    Layout.new(name: "board", label: "Board", partial: "tables/board", embed: nil),
    Layout.new(name: "calendar", label: "Calendar", partial: "tables/calendar", embed: nil)
  ].index_by(&:name).freeze

  def self.names = ALL.keys

  def self.fetch(name) = ALL.fetch(name.to_s, ALL["grid"])
end
