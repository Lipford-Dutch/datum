require "test_helper"

# A var() naming a token nothing defines makes its whole rule invalid, and
# the browser says nothing: the gap or margin is just gone.
class CssTokensTest < ActiveSupport::TestCase
  test "every custom property a stylesheet uses is defined" do
    sources = Rails.root.glob("app/{assets/stylesheets,javascript,views,helpers}/**/*.{css,js,erb,rb}").map(&:read)
    defined = sources.flat_map { it.scan(/(--[a-z][\w-]*)["']?\s*[:,]/) }.flatten.to_set # --name: in CSS, "--name", in setProperty
    used = Rails.root.glob("app/assets/stylesheets/**/*.css").flat_map { |file| file.read.scan(/var\((--[\w-]+)\s*\)/).flatten.map { [ file.basename.to_s, it ] } }
    assert_operator used.size, :>, 100
    assert_empty used.uniq.reject { |_, name| defined.include?(name) }
  end
end
