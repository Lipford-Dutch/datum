# M15: a change that cannot be saved because the disk is full (DiskFull)
# answers 507 with a sentence that says nothing was lost, never a 500. The
# page is not redirected, so what the member typed is still in the form
# behind it; the grid and autosave show the sentence and keep their text.
module DiskFullRefusal
  extend ActiveSupport::Concern

  included do
    # Declared before every other handler (included first), so the narrower
    # ones (a busy database's 503) are asked first.
    rescue_from ActiveRecord::StatementInvalid, SQLite3::Exception, with: :refuse_disk_full
  end

  private
    def refuse_disk_full(error)
      raise error unless DiskFull.error?(error)

      DiskFull.seen!
      respond_to do |format|
        format.json { render json: { errors: [ DiskFull::SENTENCE ] }, status: :insufficient_storage }
        format.any { render plain: DiskFull::SENTENCE, status: :insufficient_storage }
      end
    end
end
