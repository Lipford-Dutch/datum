# One stream per table: every change to its rows and fields, as a small JSON
# signal ({ event, row, changed, by }) sent by Rows::Write and Fields::Shape.
# Only a member who may view the table can subscribe. When who may see the
# table changes (Page::Broadcasts::RECHECK on its stream), or what this member
# may see does (the same on Member#access_stream: a role change), each
# subscription asks Access again and stops streaming if the answer is now no,
# sending one last { event: "closed" } so the grid can say the table is gone
# instead of waiting on a silent stream; the recheck itself is not passed on.
# The grid (M5) listens.
class TableChannel < ApplicationCable::Channel
  RECHECK = Page::Broadcasts::RECHECK.stringify_keys

  def subscribed
    @table = Page.find_by(id: params[:table_id])
    return reject unless @table&.table? && allowed?

    stream_from Rows::Write.stream(@table), coder: ActiveSupport::JSON do |message|
      message == RECHECK ? recheck : transmit(message)
    end
    stream_from current_member.access_stream, coder: ActiveSupport::JSON do |message|
      recheck if message == RECHECK
    end
  end

  private
    def recheck
      return if allowed?

      transmit({ event: "closed" })
      stop_all_streams
    end

    def allowed?
      Access.new(current_member.reload).allow?(:view, @table.reload)
    rescue ActiveRecord::RecordNotFound
      false
    end
end
