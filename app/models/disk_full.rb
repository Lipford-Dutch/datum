# M15: the disk datum keeps its data on is full (SQLite answers "database or
# disk is full"). Reading must keep working, so the bookkeeping a read does
# (counting toward a rate limit, noting when a session or token was last
# used) gives up quietly: a limit that cannot be counted does not block a
# read. A change that cannot be saved is answered 507 with SENTENCE
# (ApplicationController, Api::V1::BaseController), and owners see a banner
# while it lasts (seen in the last RECENT, in this process).
module DiskFull
  SENTENCE = "The disk datum stores its data on is full. Free some space; nothing was lost.".freeze
  RECENT = 10.minutes

  class << self
    # Whether error, or what caused it, is SQLite's disk-full error.
    def error?(error)
      while error
        return true if error.is_a?(SQLite3::FullException) || error.message.to_s.include?("database or disk is full")

        error = error.cause
      end
      false
    end

    # Runs the block; on a full disk notes it and answers returning instead.
    def tolerate(returning: nil)
      yield
    rescue ActiveRecord::ActiveRecordError, SQLite3::Exception => error
      raise unless error?(error)

      seen!
      returning
    end

    def seen! = @seen_at = Time.current

    def recent? = @seen_at.present? && @seen_at > RECENT.ago

    # The cache the rate limits count in, giving up quietly on a full disk.
    def cache = @cache ||= Cache.new
  end

  # Rails.cache, with every write (and the read beside it) tolerating a full
  # disk: a count that cannot be kept answers nil, which no limit refuses.
  class Cache
    %i[increment decrement write read fetch delete].each do |name|
      define_method(name) { |*args, **options, &block| DiskFull.tolerate { Rails.cache.public_send(name, *args, **options, &block) } }
    end
  end
end
