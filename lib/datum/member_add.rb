require "optparse"

module Datum
  # `bin/datum member add`: creates a member for headless setup. Parses its
  # arguments and reads the password in plain Ruby, then loads Rails only to
  # save the member. Returns the exit status.
  class MemberAdd
    USAGE = "Usage: bin/datum member add --name NAME --email EMAIL --role owner|editor|viewer " \
            "(the password is read from standard input)".freeze

    def initialize(argv, stdin: $stdin, stdout: $stdout, stderr: $stderr)
      @argv, @stdin, @stdout, @stderr = argv, stdin, stdout, stderr
    end

    def run
      options = parse or return 2
      password = read_password
      require File.expand_path("../../config/environment", __dir__)

      member = ::Member.new(**options, password: password, password_confirmation: password)
      save(member)
    rescue ActiveRecord::StatementInvalid, SQLite3::Exception => error
      if readonly_error?(error)
        @stderr.puts "datum: #{Datum.data_path} is read-only. Make the data folder writable and try again."
      else
        @stderr.puts "datum: could not save the member: #{error.message}"
      end
      1
    end

    private
      def parse
        options = {}
        OptionParser.new do |parser|
          parser.on("--name NAME") { options[:name] = it }
          parser.on("--email EMAIL") { options[:email] = it }
          parser.on("--role ROLE") { options[:role] = it }
        end.parse!(@argv)
        missing = %i[name email role] - options.keys
        return options if missing.empty? && @argv.empty?

        @stderr.puts "datum: missing --#{missing.join(", --")}" if missing.any?
        @stderr.puts "datum: unexpected #{@argv.join(" ")}" if @argv.any?
        @stderr.puts USAGE
        nil
      rescue OptionParser::ParseError => e
        @stderr.puts "datum: #{e.message}", USAGE
        nil
      end

      # A terminal gets a prompt that does not echo; a pipe gives its first line.
      def read_password
        if @stdin.tty?
          require "io/console"
          @stdin.getpass("Password: ")
        else
          @stdin.gets.to_s.chomp
        end
      end

      def save(member)
        if member.save
          @stdout.puts "Added #{member.name} <#{member.email}> as #{member.role}."
          0
        else
          @stderr.puts "datum: #{member.errors.full_messages.to_sentence}."
          1
        end
      rescue ActiveRecord::RecordNotUnique
        @stderr.puts "datum: Email is already used by a member."
        1
      end

      def readonly_error?(error)
        error.is_a?(SQLite3::ReadOnlyException) || error.cause.is_a?(SQLite3::ReadOnlyException) || error.message.include?("readonly")
      end
  end
end
