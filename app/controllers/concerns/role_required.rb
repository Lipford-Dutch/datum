# Answers 404 for a page the signed-in member's role may not use, so the page
# does not reveal that it exists. Not the page access check (that is M2).
module RoleRequired
  extend ActiveSupport::Concern

  class_methods do
    # require_role :owner lets in owners; :editor lets in editors and owners.
    def require_role(role, **options)
      raise ArgumentError, "unknown role #{role}" unless role.to_s.in?(Member::ROLES)

      before_action(**options) { render_not_found unless Current.member&.public_send(:"#{role}?") }
    end
  end
end
