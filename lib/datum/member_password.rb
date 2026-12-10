require "optparse"

module Datum
  # `bin/datum member password --email E` (M15): sets a member's password,
  # read from standard input like member add, for an owner who has lost
  # theirs (datum sends no email, so there is no other way back in when no
  # other owner can make a reset link). Every session the member had is
  # signed out. Returns the exit status.
  class MemberPassword
    USAGE = "Usage: bin/datum member password --email EMAIL (the new password is read from standard input)".freeze

    def initialize(argv, stdin: $stdin, stdout: $stdout, stderr: $stderr)
      @argv, @stdin, @stdout, @stderr = argv, stdin, stdout, stderr
    end

    def run
      email = parse or return 2
      password = read_password
      require File.expand_path("../../config/environment", __dir__)

      member = ::Member.people.find_by(email: email.strip.downcase)
      return fail("no member has the email #{email}") unless member

      save(member, password)
    end

    private
      def parse
        email = nil
        OptionParser.new { it.on("--email EMAIL") { email = it } }.parse!(@argv)
        return email if email && @argv.empty?

        @stderr.puts "datum: missing --email" unless email
        @stderr.puts "datum: unexpected #{@argv.join(" ")}" if @argv.any?
        @stderr.puts USAGE
        nil
      rescue OptionParser::ParseError => e
        @stderr.puts "datum: #{e.message}", USAGE
        nil
      end

      def read_password
        if @stdin.tty?
          require "io/console"
          @stdin.getpass("New password: ")
        else
          @stdin.gets.to_s.chomp
        end
      end

      def save(member, password)
        ::Member.transaction do
          member.assign_attributes(password: password, password_confirmation: password)
          unless member.save(context: :password_change)
            return fail(member.errors.full_messages.to_sentence)
          end

          member.sessions.destroy_all
        end
        member.disconnect
        @stdout.puts "Set a new password for #{member.name} <#{member.email}>. Their other sessions are signed out."
        0
      end

      def fail(message)
        @stderr.puts "datum: #{message}."
        1
      end
  end
end
