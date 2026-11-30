require "optparse"

module Datum
  # `bin/datum demo [--owner EMAIL]` and `bin/datum demo remove` (M15): adds
  # the sample workspace (Demo) as an owner (the first one when none is
  # named), or deletes what it made for good (Demo::Removal). Removing says
  # first what members added; rows they added to its tables and links into
  # it from their tables are deleted only with --delete-added-rows and
  # --delete-links. Returns the exit status.
  class DemoCommand
    USAGE = "Usage: bin/datum demo [--owner EMAIL], or bin/datum demo remove [--owner EMAIL] [--delete-added-rows] [--delete-links]".freeze

    def initialize(argv, stdout: $stdout, stderr: $stderr)
      @argv, @stdout, @stderr = argv.dup, stdout, stderr
    end

    def run
      email = nil
      @confirm = { rows: false, links: false }
      OptionParser.new do |parser|
        parser.on("--owner EMAIL") { email = it }
        parser.on("--delete-added-rows") { @confirm[:rows] = true }
        parser.on("--delete-links") { @confirm[:links] = true }
      end.parse!(@argv)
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

        removal = ::Demo::Removal.new(owner)
        describe(removal.plan)
        result = removal.remove(**@confirm)
        return (@stderr.puts("datum: #{result.problems.join(" ")} Add --delete-added-rows or --delete-links.") || 1) unless result.ok?

        @stdout.puts "Deleted the sample workspace for good."
        0
      end

      # What will go and what is kept, as the confirmation screen says it.
      def describe(plan)
        @stdout.puts "Members' pages moved to the top level: #{plan.moving.map(&:name).to_sentence}." if plan.moving.any?
        @stdout.puts "Going with the sample's tables: #{plan.with_tables.to_sentence}." if plan.with_tables.any?
        plan.added_rows.each { @stdout.puts "Rows added to #{it[:table]}: #{it[:count]} (#{it[:names].to_sentence})." }
        @stdout.puts "Links into the sample from other tables: #{plan.links.map(&:name).to_sentence}." if plan.links.any?
        @stdout.puts "Reading through them, and so showing an error: #{plan.readers.map(&:name).to_sentence}." if plan.readers.any?
      end

      def usage
        @stderr.puts USAGE
        2
      end
  end
end
