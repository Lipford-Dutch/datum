require "json"
require "uri"
require "fileutils"

# Profile storage for bin/datum remote commands (~/.config/datum/profiles.json,
# mode 0600) with strict token-origin pinning. Pure Ruby stdlib only.
module Datum
  module Cli
    class Profiles
      class Error < StandardError; end

      def self.default_path
        return ENV["DATUM_PROFILES_PATH"] if ENV["DATUM_PROFILES_PATH"] && !ENV["DATUM_PROFILES_PATH"].empty?

        config_home = ENV["XDG_CONFIG_HOME"]
        config_home = File.expand_path("~/.config") if config_home.nil? || config_home.empty?
        File.join(config_home, "datum", "profiles.json")
      end

      def self.origin_of(url)
        uri = URI.parse(url.to_s.strip)
        raise Error, "Invalid URL: #{url.inspect}. Use http:// or https://." unless uri.is_a?(URI::HTTP) && uri.host && !uri.host.empty?

        "#{uri.scheme.downcase}://#{uri.host.downcase}:#{uri.port}"
      rescue URI::InvalidURIError
        raise Error, "Invalid URL: #{url.inspect}."
      end

      def initialize(path: self.class.default_path)
        @path = path
      end

      def load
        return { "default" => nil, "profiles" => {} } unless File.exist?(@path)

        data = JSON.parse(File.read(@path))
        return { "default" => nil, "profiles" => {} } unless data.is_a?(Hash)

        {
          "default" => data["default"],
          "profiles" => data["profiles"].is_a?(Hash) ? data["profiles"] : {}
        }
      rescue JSON::ParserError
        raise Error, "Profile file #{@path} is not valid JSON."
      end

      def save(data)
        dir = File.dirname(@path)
        FileUtils.mkdir_p(dir)
        File.chmod(0o700, dir) rescue nil
        tmp = "#{@path}.tmp.#{Process.pid}"
        File.open(tmp, File::WRONLY | File::CREAT | File::TRUNC, 0o600) do |file|
          file.write(JSON.pretty_generate(data) + "\n")
        end
        File.chmod(0o600, tmp)
        File.rename(tmp, @path)
      end

      def set(name:, url:, token:)
        origin = self.class.origin_of(url)
        clean_url = url.to_s.strip.sub(%r{/+\z}, "")
        data = load
        data["profiles"][name] = { "url" => clean_url, "origin" => origin, "token" => token.to_s.strip }
        data["default"] ||= name
        save(data)
        data["profiles"][name]
      end

      def use(name)
        data = load
        raise Error, "No profile named #{name.inspect}." unless data["profiles"].key?(name)

        data["default"] = name
        save(data)
      end

      def remove(name)
        data = load
        raise Error, "No profile named #{name.inspect}." unless data["profiles"].key?(name)

        data["profiles"].delete(name)
        data["default"] = data["profiles"].keys.first if data["default"] == name
        save(data)
      end

      # Resolves [url, token] from flags, env, and stored profiles, enforcing
      # strict token-origin pinning when a profile token is used.
      def resolve(url: nil, token: nil, profile: nil)
        data = load
        profile_name = profile || ENV["DATUM_PROFILE"]
        profile_name = data["default"] if (profile_name.nil? || profile_name.empty?) && (url.nil? || token.nil?)
        stored = profile_name && !profile_name.empty? ? data["profiles"][profile_name] : nil
        raise Error, "No profile named #{profile_name.inspect}." if profile && !profile.empty? && stored.nil?

        resolved_url = (url && !url.empty? ? url : ENV["DATUM_URL"])
        resolved_url = stored["url"] if (resolved_url.nil? || resolved_url.empty?) && stored

        explicit_token = (token && !token.empty? ? token : ENV["DATUM_TOKEN"])
        resolved_token = explicit_token
        token_from_profile = false
        if (resolved_token.nil? || resolved_token.empty?) && stored
          resolved_token = stored["token"]
          token_from_profile = true
        end

        raise Error, "No datum URL given. Pass --url, set DATUM_URL, or run `bin/datum auth login`." if resolved_url.nil? || resolved_url.empty?
        raise Error, "No API token given. Pass --token, set DATUM_TOKEN, or run `bin/datum auth login`." if resolved_token.nil? || resolved_token.empty?

        requested_origin = self.class.origin_of(resolved_url)
        if token_from_profile && stored
          pinned_origin = stored["origin"] || self.class.origin_of(stored["url"])
          if requested_origin != pinned_origin
            raise Error, "Refusing to send token from profile #{profile_name.inspect} (#{pinned_origin}) to different origin #{requested_origin}. Pass --token explicitly or add a profile for that URL."
          end
        end

        [ resolved_url.to_s.strip.sub(%r{/+\z}, ""), resolved_token.to_s.strip ]
      end
    end
  end
end
