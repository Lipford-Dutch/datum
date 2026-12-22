# #136: whether datum can make an image's preview (a thumbnail in the grid,
# an image's smaller copy in a page body). That needs an image processor,
# libvips through ruby-vips; without it a preview would fail with a 500, so
# where it cannot load none is offered, and a file keeps its name and its
# download. Asked once per process.
module Datum
  class << self
    def previews?
      return @previews unless @previews.nil?

      @previews = begin
        require "vips"
        true
      rescue LoadError, StandardError
        false
      end
    end
  end
end
