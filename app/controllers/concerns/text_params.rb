# Parameters that must be one piece of text (M13): a list or an object sent
# in their place answers 422 with a sentence, never an error page.
module TextParams
  extend ActiveSupport::Concern

  # Raised for a parameter that is not one piece of text.
  class WrongShape < StandardError; end

  included do
    rescue_from WrongShape, with: :render_wrong_shape
  end

  private
    # params[key] as text, or nil when it was not sent.
    def text_param(key)
      value = params[key]
      return nil if value.nil?
      raise WrongShape, "#{key} must be text." unless value.is_a?(String)

      value
    end

    def render_wrong_shape(error)
      render plain: "This request is not in a shape datum reads: #{error.message}", status: :unprocessable_entity
    end
end
