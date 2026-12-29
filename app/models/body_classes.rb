# The classes a stored body (a page's, a comment's) or a form's text is drawn
# with: the ones the editor and datum's own views write. Any other is dropped
# as the text is drawn (EmbedsHelper); its element and words stay, and so does
# what is stored. A class the editor or a view starts to write is added here.
module BodyClasses
  NAMES = [
    # The editor (Lexxy): tables, and a list item that holds only a list.
    *%w[ lexxy-content__table-wrapper lexxy-content__table-cell--header lexxy-nested-listitem ],
    # Action Text, as it draws: images side by side.
    "attachment-gallery",
    # datum's views of a file, a mention and something deleted since.
    *%w[ attachment attachment__caption attachment__name attachment__size mention embed__placeholder ]
  ].freeze
  # The names that vary: how many images are side by side, and a file's look
  # and its name's extension.
  PATTERN = /\A(?:attachment-gallery--\d+|attachment--[a-z0-9]+)\z/i

  def self.keep_known(fragment)
    fragment.css("[class]").each do |node|
      kept = node["class"].split.select { |name| NAMES.include?(name) || PATTERN.match?(name) }
      kept.any? ? node["class"] = kept.join(" ") : node.remove_attribute("class")
    end
  end
end
