# A request that meets a busy database (another write holding it past
# SQLite's wait) answers 503 with a sentence, never a 500; the grid tries
# again (grid/api.js). Rows::Write has already tried its write twice.
module BusyWorkspace
  extend ActiveSupport::Concern

  SENTENCE = "The workspace is busy. Try again in a moment.".freeze

  included do
    rescue_from ActiveRecord::StatementTimeout, with: :workspace_busy
  end

  private
    def workspace_busy
      response.headers["Retry-After"] = "1"
      respond_to do |format|
        format.json { render json: { errors: [ SENTENCE ] }, status: :service_unavailable }
        format.any { render plain: SENTENCE, status: :service_unavailable }
      end
    end
end
