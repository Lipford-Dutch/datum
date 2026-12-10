# A web address. Without a scheme, https:// is assumed; any scheme but http
# and https is refused, so a link in datum can never run script.
class Field::Types::Url < Field::Types::Text
  MAXIMUM = 2_000

  def self.label = "URL"

  private
    def checked(text)
      text = "https://#{text}" unless text.match?(/\A[a-z][a-z0-9+.-]*:/i)
      uri = URI.parse(text)
      return text if uri.is_a?(URI::HTTP) && uri.host.present? && !text.match?(/\s/)

      invalid "must be a web address, like https://example.com"
    rescue URI::InvalidURIError
      invalid "must be a web address, like https://example.com"
    end
end
