# Until the workspace has a member, every page sends the visitor to /setup.
module FirstRun
  extend ActiveSupport::Concern

  included do
    before_action :require_setup
  end

  class_methods do
    def allow_before_setup(**options)
      skip_before_action :require_setup, **options
    end
  end

  private
    def require_setup
      redirect_to setup_path unless Member.exists?
    end
end
