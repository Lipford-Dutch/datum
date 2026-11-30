# Each function's one-line help in the formula editor, read from the
# member's reference, docs/FORMULAS.md: the first sentence under the
# function's heading, so the help is written once. The docs test
# (test/lib/formula/docs_test.rb) checks the same file against the engine,
# and test/models/computed_help_test.rb checks that every function has help.
module Computed::Help
  REFERENCE = Rails.root.join("docs/FORMULAS.md")

  # { "IF" => "IF(condition, value if true, value if false) gives ..." }
  def self.functions
    @functions ||= parse(File.read(REFERENCE)).freeze
  end

  def self.for(name) = functions[name.to_s.upcase]

  # The first sentence of the first paragraph of each "### NAME" section,
  # without its backticks.
  def self.parse(text)
    text.split(/^### /).drop(1).to_h do |section|
      name, body = section.split("\n", 2)
      paragraph = body.to_s.strip.split(/\n\s*\n/).first.to_s.gsub(/\s*\n\s*/, " ")
      sentence = paragraph[/\A.*?\.(?=\s|\z)/m] || paragraph
      [ name.strip, sentence.delete("`") ]
    end
  end
end
