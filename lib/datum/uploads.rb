require "tempfile"
require "json"

# The largest file datum takes, from DATUM_MAX_UPLOAD_MB (a whole number of
# megabytes); 25 when unset. A public form has a smaller limit of its own
# (Datum::PublicFormLimit).
module Datum
  MAX_UPLOAD_MB_DEFAULT = 25

  class << self
    def max_upload_mb
      text = ENV["DATUM_MAX_UPLOAD_MB"].to_s.strip
      return MAX_UPLOAD_MB_DEFAULT if text.empty?

      number = Integer(text, 10) rescue nil
      raise ArgumentError, "DATUM_MAX_UPLOAD_MB is #{text.inspect}, which is not a whole number of megabytes." unless number&.positive?

      number
    end

    def max_upload_bytes = max_upload_mb * 1024 * 1024

    def upload_too_large = "A file is larger than #{max_upload_mb} MB, the most this workspace takes."
  end

  # Enforces the limit on files sent in a form while they are read: each is
  # written to its temporary file only up to the limit, then the request is
  # refused with 413, so one upload cannot fill the disk. A direct upload
  # names its size first and is refused there (FileAccess::Uploads).
  class UploadLimit
    FACTORY = "rack.multipart.tempfile_factory".freeze

    # A temporary file that stops the request when it grows past limit.
    class File < ::Tempfile
      attr_accessor :limit

      def <<(content)
        written = (@written = (@written || 0) + content.bytesize)
        if limit && written > limit
          close!
          throw UploadLimit
        end
        super
      end
    end

    def initialize(app)
      @app = app
    end

    def call(env)
      limit = Datum.max_upload_bytes
      env[FACTORY] = lambda do |filename, _content_type|
        File.new([ "datum-upload", ::File.extname(filename.to_s.delete("\0"))[0, 20].to_s.gsub(/[^.\w-]/, "_") ], binmode: true).tap { it.limit = limit }
      end
      answer = nil
      catch(UploadLimit) { answer = @app.call(env) }
      answer || refuse(env)
    end

    private
      def refuse(env)
        sentence = Datum.upload_too_large
        json = env["HTTP_ACCEPT"].to_s.include?("json")
        body = json ? JSON.generate(error: sentence, errors: [ sentence ]) : "#{sentence}\n"
        [ 413, { "content-type" => "#{json ? "application/json" : "text/plain"}; charset=utf-8", "cache-control" => "no-store" }, [ body ] ]
      end
  end
end
