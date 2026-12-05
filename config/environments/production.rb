require "active_support/core_ext/integer/time"

Rails.application.configure do
  # Settings specified here will take precedence over those in config/application.rb.

  # Code is not reloaded between requests.
  config.enable_reloading = false

  # Eager load code on boot for better performance and memory savings (ignored by Rake tasks).
  config.eager_load = true

  # Full error reports are disabled.
  config.consider_all_requests_local = false

  # Turn on fragment caching in view templates.
  config.action_controller.perform_caching = true

  # Cache assets for far-future expiry since they are all digest stamped.
  config.public_file_server.headers = { "cache-control" => "public, max-age=#{1.year.to_i}" }

  # Enable serving of images, stylesheets, and JavaScripts from an asset server.
  # config.asset_host = "http://assets.example.com"

  # Store uploaded files on the local file system (see config/storage.yml for options).
  config.active_storage.service = :local

  # M15: where datum is served from (Datum::Deployment, docs/INSTALL.md).
  deployment = Datum::Deployment.new
  begin
    deployment.url
    deployment.trusted_proxies
  rescue ArgumentError => error
    abort "datum cannot start: #{error.message}"
  end

  # M15: with no SECRET_KEY_BASE given, the secret key the image's first start
  # made in the data folder (bin/docker-entrypoint), so every process reads
  # the same one, `docker compose exec datum bin/datum ...` too.
  key_file = Datum.data_path.join("secret_key_base")
  config.secret_key_base = key_file.read.strip if ENV["SECRET_KEY_BASE"].to_s.empty? && key_file.file?

  # DATUM_URL=https://...: HTTPS only. Cookies are secure and browsers are
  # told to keep to HTTPS; the proxy in front ends TLS, so a request it
  # passes on is taken as HTTPS unless it says plain HTTP, which is sent to
  # HTTPS. Unset or http://: plain HTTP, for a home network. The health
  # check answers either way.
  config.assume_ssl = deployment.https?
  config.force_ssl = deployment.https?
  config.ssl_options = { redirect: { exclude: ->(request) { request.path == "/up" } } }
  # A request the proxy marks as plain HTTP is sent to HTTPS (Datum::HttpsRedirect).
  config.middleware.insert_before 0, Datum::HttpsRedirect, deployment.url, deployment.trusted_proxies if deployment.https?

  # Log to STDOUT with the current request id as a default log tag (docker
  # logs reads it). Tokens, passwords and emails are filtered from parameters
  # and paths (config/initializers/filter_parameter_logging.rb).
  config.log_tags = [ :request_id ]
  config.logger   = ActiveSupport::TaggedLogging.logger(STDOUT)

  # Change to "debug" to log everything (including potentially personally-identifiable information!).
  config.log_level = ENV.fetch("RAILS_LOG_LEVEL", "info")

  # Prevent health checks from clogging up the logs.
  config.silence_healthcheck_path = "/up"

  # Don't log any deprecations.
  config.active_support.report_deprecations = false

  # Replace the default in-process memory cache store with a durable alternative.
  config.cache_store = :solid_cache_store

  # Replace the default in-process and non-durable queuing backend for Active Job.
  config.active_job.queue_adapter = :solid_queue
  config.solid_queue.connects_to = { database: { writing: :queue } }

  # Ignore bad email addresses and do not raise email delivery errors.
  # Set this to true and configure the email server for immediate delivery to raise delivery errors.
  # config.action_mailer.raise_delivery_errors = false

  # Set host to be used by links generated in mailer templates.
  config.action_mailer.default_url_options = { host: "example.com" }

  # Specify outgoing SMTP server. Remember to add smtp/* credentials via bin/rails credentials:edit.
  # config.action_mailer.smtp_settings = {
  #   user_name: Rails.application.credentials.dig(:smtp, :user_name),
  #   password: Rails.application.credentials.dig(:smtp, :password),
  #   address: "smtp.example.com",
  #   port: 587,
  #   authentication: :plain
  # }

  # Enable locale fallbacks for I18n (makes lookups for any locale fall back to
  # the I18n.default_locale when a translation cannot be found).
  config.i18n.fallbacks = true

  # Do not dump schema after migrations.
  config.active_record.dump_schema_after_migration = false

  # Only use :id for inspections in production.
  config.active_record.attributes_for_inspect = [ :id ]

  # M15: DATUM_URL's host is the only one served (DNS rebinding protection),
  # and its origin the only one live updates take; unset, any host name and
  # the page's own origin. The health check answers on any host, for Docker's.
  config.hosts = deployment.hosts
  config.host_authorization = { exclude: ->(request) { request.path == "/up" } }
  config.action_cable.allowed_request_origins = deployment.cable_origins if deployment.cable_origins
end
