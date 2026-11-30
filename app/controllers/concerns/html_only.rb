# Screens that are HTML and nothing else: a request that does not take HTML
# (Accept: application/json, or /pages/1.json) gets 406, not a template error.
# A Turbo request that also takes a stream is fine: it takes HTML too.
module HtmlOnly
  extend ActiveSupport::Concern

  class_methods do
    def html_only(**options)
      before_action :refuse_other_formats, **options
    end
  end

  private
    def refuse_other_formats
      raise ActionController::UnknownFormat unless request.formats.any? { it.html? || it == Mime::ALL }
    end
end
