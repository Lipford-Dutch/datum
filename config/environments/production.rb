require "active_support/core_ext/integer/time"

Rails.application.configure do
  config.enable_reloading = false
  config.eager_load = true
  config.consider_all_requests_local = false
  config.action_controller.perform_caching = true
  config.public_file_server.headers = { "cache-control" => "public, max-age=#{1.year.to_i}" }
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

  # RAILS_LOG_LEVEL=debug can log personal information.
  config.log_level = ENV.fetch("RAILS_LOG_LEVEL", "info")
  config.silence_healthcheck_path = "/up"
  config.active_support.report_deprecations = false
  config.cache_store = :solid_cache_store
  config.active_job.queue_adapter = :solid_queue
  config.solid_queue.connects_to = { database: { writing: :queue } }

  config.i18n.fallbacks = true
  config.active_record.dump_schema_after_migration = false
  config.active_record.attributes_for_inspect = [ :id ]

  # M15: DATUM_URL's host is the only one served (DNS rebinding protection),
  # and its origin the only one live updates take; unset, any host name and
  # the page's own origin. The health check answers on any host, for Docker's.
  config.hosts = deployment.hosts
  config.host_authorization = { exclude: ->(request) { request.path == "/up" } }
  config.action_cable.allowed_request_origins = deployment.cable_origins if deployment.cable_origins
end
