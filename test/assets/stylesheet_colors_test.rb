require "test_helper"

# Colors live in tokens.css only; every other stylesheet uses its variables.
class StylesheetColorsTest < ActiveSupport::TestCase
  HEX_COLOR = /#(?:\h{8}|\h{6}|\h{3,4})\b/

  test "no stylesheet other than tokens.css contains a hex color" do
    stylesheets = Dir[Rails.root.join("app/assets/stylesheets/**/*.css")]
    assert_includes stylesheets.map { File.basename(it) }, "tokens.css"

    offenders = stylesheets.reject { File.basename(it) == "tokens.css" }.flat_map do |path|
      File.readlines(path).each_with_index.filter_map do |line, index|
        "#{Pathname(path).relative_path_from(Rails.root)}:#{index + 1}: #{line.strip}" if line.match?(HEX_COLOR)
      end
    end

    assert_empty offenders, "hex colors outside tokens.css:\n#{offenders.join("\n")}"
  end
end
