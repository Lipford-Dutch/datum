# One stream per table: every change to its rows and fields, as a small JSON
# signal ({ event, row, changed, by }) sent by Rows::Write and Fields::Shape.
# Only a member who may view the table can subscribe. When who may see the
# table changes (Page::Broadcasts::RECHECK), each subscription asks Access
# again and stops streaming if the answer is now no; that message is not
# passed on. The grid (M5) listens.
class TableChannel < ApplicationCable::Channel
  def subscribed
    @table = Page.find_by(id: params[:table_id])
    return reject unless @table&.table? && allowed?

    stream_from Rows::Write.stream(@table), coder: ActiveSupport::JSON do |message|
      if message == Page::Broadcasts::RECHECK.stringify_keys
        stop_all_streams unless allowed?
      else
        transmit message
      end
    end
  end

  private
    def allowed?
      Access.new(current_member.reload).allow?(:view, @table.reload)
    rescue ActiveRecord::RecordNotFound
      false
    end
end
