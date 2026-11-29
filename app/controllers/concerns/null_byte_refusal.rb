# Answers 400 to any request whose parameters hold a null byte, before any
# other check runs: SQLite and bcrypt raise on one, and no form needs it.
module NullByteRefusal
  extend ActiveSupport::Concern

  included do
    prepend_before_action :refuse_null_bytes
  end

  private
    def refuse_null_bytes
      if null_byte?(request.path_parameters) || null_byte?(request.query_parameters) || null_byte?(request.request_parameters)
        render file: Rails.public_path.join("400.html"), status: :bad_request, layout: false
      end
    end

    def null_byte?(value)
      case value
      when Hash then value.any? { |key, inner| null_byte?(key) || null_byte?(inner) }
      when Array then value.any? { null_byte?(it) }
      when String, Symbol then value.to_s.include?("\0")
      else false
      end
    end
end
