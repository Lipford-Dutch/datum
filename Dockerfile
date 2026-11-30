# syntax=docker/dockerfile:1
# check=error=true

# datum's production image (M15). docs/INSTALL.md says how to run it; most
# people use compose.yml:
#   docker compose up -d
# By hand:
#   docker build -t datum .
#   docker run -d -p 3000:80 -v datum-data:/data --name datum datum
# Every database and stored file is in /data (DATUM_DATA), one volume. The
# first start makes a secret key there when none is given (bin/docker-entrypoint).
# Nothing secret is built in: .dockerignore keeps keys, databases and logs out,
# and the precompile step's own throwaway secret is removed in its layer.
# Root owns the code; the app's user may write only tmp, log and /data.

# Make sure RUBY_VERSION matches the Ruby version in .ruby-version
ARG RUBY_VERSION=3.4.13
FROM docker.io/library/ruby:$RUBY_VERSION-slim AS base

# Rails app lives here
WORKDIR /rails

# curl for the health check, jemalloc for memory, libvips for image
# previews, sqlite3 for looking into a database by hand.
RUN apt-get update -qq && \
    apt-get install --no-install-recommends -y curl libjemalloc2 libvips sqlite3 && \
    ln -s /usr/lib/$(uname -m)-linux-gnu/libjemalloc.so.2 /usr/local/lib/libjemalloc.so && \
    rm -rf /var/lib/apt/lists /var/cache/apt/archives

# Production, the gems without the development and test groups, jemalloc,
# the data volume, and background jobs inside the web server (one process).
ENV RAILS_ENV="production" \
    BUNDLE_DEPLOYMENT="1" \
    BUNDLE_PATH="/usr/local/bundle" \
    BUNDLE_WITHOUT="development:test" \
    LD_PRELOAD="/usr/local/lib/libjemalloc.so" \
    DATUM_DATA="/data" \
    SOLID_QUEUE_IN_PUMA="1" \
    PORT="80"

# Throw-away build stage to reduce size of final image
FROM base AS build

# Install packages needed to build gems
RUN apt-get update -qq && \
    apt-get install --no-install-recommends -y build-essential git libyaml-dev pkg-config && \
    rm -rf /var/lib/apt/lists /var/cache/apt/archives

# Install application gems
COPY vendor/* ./vendor/
COPY Gemfile Gemfile.lock ./

RUN bundle install && \
    rm -rf ~/.bundle/ "${BUNDLE_PATH}"/ruby/*/cache "${BUNDLE_PATH}"/ruby/*/bundler/gems/*/.git && \
    # -j 1 disable parallel compilation to avoid a QEMU bug: https://github.com/rails/bootsnap/issues/495
    bundle exec bootsnap precompile -j 1 --gemfile

# Copy application code
COPY . .

# Precompile bootsnap code for faster boot times.
# -j 1 disable parallel compilation to avoid a QEMU bug: https://github.com/rails/bootsnap/issues/495
RUN bundle exec bootsnap precompile -j 1 app/ lib/

# Precompiling assets for production without requiring secret RAILS_MASTER_KEY
RUN SECRET_KEY_BASE_DUMMY=1 ./bin/rails assets:precompile && rm -rf tmp/cache tmp/local_secret.txt log/*.log

# Final stage for app image
FROM base

# The gems and the code belong to root, so the app cannot change its own
# code; its user owns only what it writes: tmp, log and the data folder (so
# a new named volume belongs to it too).
COPY --from=build "${BUNDLE_PATH}" "${BUNDLE_PATH}"
COPY --from=build /rails /rails
RUN groupadd --system --gid 1000 rails && \
    useradd rails --uid 1000 --gid 1000 --create-home --shell /bin/bash && \
    mkdir -p /data /rails/tmp /rails/log && \
    chown -R rails:rails /data /rails/tmp /rails/log
USER 1000:1000

VOLUME /data

# Entrypoint makes the secret key on first start and prepares the databases.
ENTRYPOINT ["/rails/bin/docker-entrypoint"]

# Healthy once the app answers /up.
HEALTHCHECK --interval=30s --timeout=5s --start-period=60s --retries=3 CMD curl -fsS -o /dev/null http://localhost:80/up || exit 1

# Puma serves directly on port 80 (PORT). Thruster, Rails' default, is left
# out: it is a proxy of its own in front of Puma, which logged every query
# string, link tokens and all, and would have to be trusted to name each
# visitor's address.
EXPOSE 80
CMD ["./bin/rails", "server"]
