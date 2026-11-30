# A member's search text as an FTS5 query that can only mean "these words"
# (M13). The text is split into words (letters and digits, as the index's
# tokenizer splits it); each word is quoted, so nothing in it is read as FTS
# syntax (a quote, *, NEAR, AND, OR, NOT, a column filter, brackets), and the
# last gets * so it matches as a prefix while the member types. Words are
# ANDed. A one-letter last word matches whole, since a one-letter prefix
# would match most of the index.
class Search::Terms
  WORD = /[\p{L}\p{N}]+/
  MAXIMUM_WORDS = 10
  MAXIMUM_LENGTH = 64

  attr_reader :words

  def initialize(text)
    @words = text.to_s.unicode_normalize.scan(WORD).map { it.first(MAXIMUM_LENGTH) }.first(MAXIMUM_WORDS)
  rescue ArgumentError, Encoding::CompatibilityError
    @words = []
  end

  def blank? = words.empty?

  # The FTS5 expression for any column.
  def match
    words.each_with_index.map { |word, index| index == words.size - 1 && word.length > 1 ? %("#{word}"*) : %("#{word}") }.join(" ")
  end

  # The same, in titles only: what ranks first.
  def title_match = "title : (#{match})"

  # A pattern that finds the words in text, for a snippet: a word that starts
  # with one of them, ignoring capitals.
  def pattern
    @pattern ||= Regexp.new("(?<![\\p{L}\\p{N}])(?:#{words.sort_by { -it.length }.map { Regexp.escape(it) }.join("|")})[\\p{L}\\p{N}]*", Regexp::IGNORECASE)
  end
end
