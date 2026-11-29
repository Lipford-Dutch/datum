# A list of pages in tree order with their depth, for choosing where to move
# a page. Built in memory from one query.
class Page::Outline
  include Enumerable

  def initialize(pages)
    @children = pages.to_a.sort_by { [ it.position, it.id ] }.group_by(&:parent_id)
  end

  # The outline without page and everything under it: the places page may move to.
  def without(page)
    @excluded = page.id
    self
  end

  # Yields each page and its depth (0 at the top level), parents before children.
  def each(&block)
    walk(nil, 0, &block)
  end

  private
    def walk(parent_id, depth, &block)
      @children.fetch(parent_id, []).each do |page|
        next if page.id == @excluded

        yield page, depth
        walk(page.id, depth + 1, &block)
      end
    end
end
