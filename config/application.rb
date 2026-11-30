require_relative "boot"

require "rails/all"

# Require the gems listed in Gemfile, including any gems
# you've limited to :test, :development, or :production.
Bundler.require(*Rails.groups)

require_relative "../lib/datum/version"
require_relative "../lib/datum/data_path"
require_relative "../lib/datum/public_form_limit"
require_relative "../lib/datum/time_zone"
require_relative "../lib/datum/api_limits"
require_relative "../lib/datum/api_errors"
require_relative "../lib/datum/deployment"
require_relative "../lib/datum/remote_ip"

module Datum
  class Application < Rails::Application
    # Initialize configuration defaults for originally generated Rails version.
    config.load_defaults 8.1

    # Please, add to the `ignore` list any other `lib` subdirectories that do
    # not contain `.rb` files, or that should not be reloaded or eager loaded.
    # Common ones are `templates`, `generators`, or `middleware`, for example.
    # lib/formula is a standalone library and lib/datum backs bin/datum; both
    # are loaded with a plain require, never by Zeitwerk.
    config.autoload_lib(ignore: %w[assets tasks formula datum])

    # Configuration for the application, engines, and railties goes here.
    #
    # These settings can be overridden in specific environments using the files
    # in config/environments, which are processed later.
    #
    # Files are streamed through the app (never a redirect to a bare file URL),
    # so FileAccess decides every request for one.
    config.active_storage.resolve_model_to_route = :rails_storage_proxy

    # M8: a public form's body over its limit is refused before Rails reads it.
    config.middleware.insert_before ActionDispatch::Cookies, Datum::PublicFormLimit
    # M11: Rails' own refusals under /api and /mcp, in their JSON shapes.
    config.middleware.use Datum::ApiErrors
    # M15: the visitor's address believes X-Forwarded-For only from trusted
    # proxies (DATUM_TRUSTED_PROXIES; Datum::Deployment), in every environment.
    config.middleware.swap ActionDispatch::RemoteIp, Datum::RemoteIp, Datum::Deployment.new.trusted_proxies

    # config.time_zone = "Central Time (US & Canada)"
    # config.eager_load_paths << Rails.root.join("extras")
  end
end
