module ApplicationCable
  class Connection < ActionCable::Connection::Base
    identified_by :current_member

    def connect
      set_current_member || reject_unauthorized_connection
    end

    private
      def set_current_member
        session = Session.resume(cookies.signed[Authentication::SESSION_COOKIE]) ||
                  Session.resume(cookies.signed[Authentication::LEGACY_SESSION_COOKIE])
        self.current_member = session.member if session
      end
  end
end
