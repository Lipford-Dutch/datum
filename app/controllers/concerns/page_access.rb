# Controllers for pages ask the one access check (Access) and answer 404 when
# it says no, so a page the member may not see does not reveal that it
# exists. Every action must ask at least once; one that forgets fails loudly
# rather than serving a page unchecked.
module PageAccess
  extend ActiveSupport::Concern

  # Raised when an action finished without asking Access anything.
  class NotChecked < StandardError; end

  included do
    helper_method :access
    after_action :verify_access_checked
    rescue_from ActiveRecord::RecordNotFound, Access::Denied, with: :render_not_found
  end

  private
    def access
      @access ||= Access.new(Current.member)
    end

    # The page with this id if the member may use it at this level; otherwise
    # raises, and the member gets 404.
    def find_page(level, id, trashed: false)
      page = Page.find_by(id: id)
      raise ActiveRecord::RecordNotFound unless page && access.allow?(level, page, trashed: trashed)

      page
    end

    # A table, or a row, the member may use at this level; otherwise 404.
    def find_table(level, id)
      find_page(level, id).tap { raise ActiveRecord::RecordNotFound unless it.table? }
    end

    def find_row(level, id, trashed: false)
      find_page(level, id, trashed: trashed).tap { raise ActiveRecord::RecordNotFound unless it.row? }
    end

    # ?batch=, a page of a list counted from 1, in batches of size: whatever
    # was sent, a batch whose offset SQLite and Rows::Query take.
    def batch_param(size) = params[:batch].to_s.to_i.clamp(1, Rows::Query::MAXIMUM_OFFSET / size + 1)

    # #128: rows read by batch (a block taking a batch number), past the end
    # read again as the last batch that has rows (1 when there are none).
    # Sets @batch to the batch shown.
    def rows_in_batch(size)
      @batch = batch_param(size)
      result = yield @batch
      last = [ (result.total + size - 1) / size, 1 ].max
      return result if @batch <= last

      yield(@batch = last)
    end

    # A parent id from a form: blank means the top level (nil).
    def find_parent(level, id)
      if id.blank?
        raise ActiveRecord::RecordNotFound unless access.allow?(level, nil)
      else
        find_page(level, id)
      end
    end

    def verify_access_checked
      raise NotChecked, "#{self.class.name}##{action_name} did not ask Access" unless access.checked?
    end
end
