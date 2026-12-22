require_relative "boot"

require "rails/all"

# Require the gems listed in Gemfile, including any gems
# you've limited to :test, :development, or :production.
Bundler.require(*Rails.groups)

require_relative "../lib/formula"
require_relative "../lib/datum/version"
require_relative "../lib/datum/data_path"
require_relative "../lib/datum/public_form_limit"
require_relative "../lib/datum/time_zone"
require_relative "../lib/datum/api_limits"
require_relative "../lib/datum/uploads"
require_relative "../lib/datum/previews"
require_relative "../lib/datum/docs"
require_relative "../lib/datum/api_errors"
require_relative "../lib/datum/deployment"
require_relative "../lib/datum/remote_ip"
require_relative "../lib/datum/https_redirect"
require_relative "../lib/datum/discovery"

module Datum
  class Application < Rails::Application
    # Initialize configuration defaults for originally generated Rails version.
    config.load_defaults 8.1

    # Please, add to the `ignore` list any other `lib` subdirectories that do
    # not contain `.rb` files, or that should not be reloaded or eager loaded.
    # Common ones are `templates`, `generators`, or `middleware`, for example.
    # lib/formula is a standalone library and lib/datum backs bin/datum; both
    # are loaded with a plain require, never by Zeitwerk.
    config.autoload_lib(ignore: %w[assets tasks formula formula.rb datum])

    # Configuration for the application, engines, and railties goes here.
    #
    # These settings can be overridden in specific environments using the files
    # in config/environments, which are processed later.
    #
    # Files are streamed through the app (never a redirect to a bare file URL),
    # so FileAccess decides every request for one.
    config.active_storage.resolve_model_to_route = :rails_storage_proxy

    # M8: a public form's body over its limit is refused before Rack::MethodOverride
    # or Rails reads or parses it into a temporary file.
    config.middleware.insert_before Rack::MethodOverride, Datum::PublicFormLimit
    # A file over the workspace's limit (DATUM_MAX_UPLOAD_MB) is refused as it is read.
    config.middleware.insert_before Rack::MethodOverride, Datum::UploadLimit
    # M11: Rails' own refusals under /api and /mcp, in their JSON shapes.
    config.middleware.use Datum::ApiErrors
    # M15: the visitor's address believes X-Forwarded-For only from trusted
    # proxies (DATUM_TRUSTED_PROXIES; Datum::Deployment), in every environment.
    # Tests stand a documentation address, 192.0.2.10, in for a proxy, so both
    # a proxied request and a direct one with a forged header can be sent.
    proxies = Rails.env.test? ? { "DATUM_TRUSTED_PROXIES" => "192.0.2.10" }.merge(ENV.to_h.compact_blank) : ENV
    trusted_proxies = begin
      Datum::Deployment.new(proxies).trusted_proxies
    rescue ArgumentError => error
      abort "datum cannot start: #{error.message}"
    end
    config.middleware.swap ActionDispatch::RemoteIp, Datum::RemoteIp, trusted_proxies

    # M15: Rails 8 limits every regular expression to 1 second (against
    # ReDoS). Decoding a large form or API body runs a regexp over all of
    # it, and on a busy machine that took longer than a second, failing a
    # request that was within its limits. 5 seconds still stops a runaway one.
    Regexp.timeout = 5

    # config.time_zone = "Central Time (US & Canada)"
    # config.eager_load_paths << Rails.root.join("extras")
  end
end
