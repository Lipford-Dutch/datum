class Imports::BaseController < ApplicationController
  rescue_from ActiveRecord::RecordNotFound, Access::Denied, with: :render_not_found

  private
    def find_import(id)
      import = Import.find_by!(id: id, member: Current.member)
      import.check_destination!
      import
    end
end
