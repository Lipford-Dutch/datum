require "test_helper"

# #100: where Help's "Docs" goes, from DATUM_DOCS_URL; datum's own docs by default.
class DocsUrlTest < ActiveSupport::TestCase
  test "datum's own docs unless DATUM_DOCS_URL names others" do
    assert_equal "https://lipfordutch.com/datum/docs/", Datum.docs_url({})
    assert_equal "https://lipfordutch.com/datum/docs/", Datum.docs_url("DATUM_DOCS_URL" => "  ")
    assert_equal "https://wiki.example.com/datum/", Datum.docs_url("DATUM_DOCS_URL" => " https://wiki.example.com/datum/ ")
    assert_equal "http://docs.lan", Datum.docs_url("DATUM_DOCS_URL" => "http://docs.lan")
  end

  test "an address that is not a web address is refused with a sentence" do
    error = assert_raises(ArgumentError) { Datum.docs_url("DATUM_DOCS_URL" => "javascript:alert(1)") }
    assert_equal 'DATUM_DOCS_URL is "javascript:alert(1)", which is not a web address. Use one that starts with https://.', error.message
    assert_raises(ArgumentError) { Datum.docs_url("DATUM_DOCS_URL" => "docs.example.com") }
  end
end
