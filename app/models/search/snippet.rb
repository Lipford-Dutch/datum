# A short piece of a page's text around the first word searched for, as
# [before, match, after] so a view can mark the match and escape the rest.
# Built from Search::Text, so only from what the member may see.
module Search::Snippet
  AROUND = 60

  def self.around(text, terms)
    text = text.to_s.squish
    found = terms.pattern.match(text) or return nil

    start = [ found.begin(0) - AROUND, 0 ].max
    before = text[start...found.begin(0)]
    after = text[found.end(0), AROUND * 2].to_s
    [ "#{"…" if start.positive?}#{before}", found[0], "#{after}#{"…" if found.end(0) + after.length < text.length}" ]
  end
end
