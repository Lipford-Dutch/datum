require "optparse"

module Datum
  # `bin/datum demo [--owner EMAIL]` and `bin/datum demo remove` (M15): adds
  # the sample workspace (Demo) as an owner (the first one when none is
  # named), or deletes it for good. Returns the exit status.
  class DemoCommand
    USAGE = "Usage: bin/datum demo [--owner EMAIL], or bin/datum demo remove [--owner EMAIL]".freeze

    def initialize(argv, stdout: $stdout, stderr: $stderr)
      @argv, @stdout, @stderr = argv.dup, stdout, stderr
    end

    def run
      email = nil
      OptionParser.new { it.on("--owner EMAIL") { email = it } }.parse!(@argv)
      remove = @argv == [ "remove" ]
      return usage unless @argv.empty? || remove

      require File.expand_path("../../config/environment", __dir__)
      owner = find_owner(email) or return 1
      remove ? remove(owner) : build(owner)
    rescue OptionParser::ParseError => error
      @stderr.puts "datum: #{error.message}", USAGE
      2
    end

    private
      def find_owner(email)
        owners = ::Member.people.where(role: "owner", deactivated_at: nil).order(:id)
        owner = email ? owners.find_by(email: email.strip.downcase) : owners.first
        return owner if owner

        @stderr.puts(email ? "datum: no active owner has the email #{email}." : "datum: there is no owner yet. Add one first: bin/datum member add --role owner ...")
        nil
      end

      def build(owner)
        welcome = ::Demo.new(owner).build
        counts = welcome.children.map { "#{it.title} (#{it.live_rows.count} rows)" }
        @stdout.puts "Added the sample workspace for #{owner.name}: #{welcome.title}, with #{counts.to_sentence}."
        0
      rescue ::Demo::Refused => refused
        @stderr.puts "datum: #{refused.message}"
        1
      end

      def remove(owner)
        return (@stdout.puts("There is no sample workspace to remove.") || 0) unless ::Demo.present?

        ::Demo.new(owner).remove
        @stdout.puts "Deleted the sample workspace for good."
        0
      end

      def usage
        @stderr.puts USAGE
        2
      end
  end
end
