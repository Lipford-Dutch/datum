require "optparse"

module Datum
  # `bin/datum agent add` (M11): adds an agent for a person and makes it a
  # token, for headless setup. The token alone goes to standard output, so a
  # script can keep it; what was done goes to standard error. Returns the
  # exit status.
  class AgentAdd
    USAGE = "Usage: bin/datum agent add --name NAME --owner EMAIL --role owner|editor|viewer [--token-name NAME] " \
            "(prints the new token)".freeze

    def initialize(argv, stdout: $stdout, stderr: $stderr)
      @argv, @stdout, @stderr = argv, stdout, stderr
    end

    def run
      options = parse or return 2
      require File.expand_path("../../config/environment", __dir__)

      owner = ::Member.people.find_by(email: options[:owner].to_s.strip.downcase)
      return fail("no member has the email #{options[:owner]}") unless owner

      save(owner, options)
    end

    private
      def parse
        options = { token_name: "Command line" }
        OptionParser.new do |parser|
          parser.on("--name NAME") { options[:name] = it }
          parser.on("--owner EMAIL") { options[:owner] = it }
          parser.on("--role ROLE") { options[:role] = it }
          parser.on("--token-name NAME") { options[:token_name] = it }
        end.parse!(@argv)
        missing = %i[name owner role] - options.keys
        return options if missing.empty? && @argv.empty?

        @stderr.puts "datum: missing --#{missing.join(", --")}" if missing.any?
        @stderr.puts "datum: unexpected #{@argv.join(" ")}" if @argv.any?
        @stderr.puts USAGE
        nil
      rescue OptionParser::ParseError => e
        @stderr.puts "datum: #{e.message}", USAGE
        nil
      end

      def save(owner, options)
        ::Member.transaction do
          agent = ::Member.add_agent(owner: owner, name: options[:name], role: options[:role])
          return fail(agent.errors.full_messages.to_sentence) unless agent.persisted?

          token = ::Token.issue(agent, name: options[:token_name])
          unless token.persisted?
            fail(token.errors.full_messages.to_sentence)
            raise ActiveRecord::Rollback
          end
          @stderr.puts "Added the agent #{agent.name} for #{owner.name} as #{agent.role}, with the token #{token.name}."
          @stdout.puts token.token
        end
        0
      end

      def fail(message)
        @stderr.puts "datum: #{message}."
        1
      end
  end
end
