require "test_helper"

# scripts/accept.sh runs on macOS's /bin/bash 3.2 and BSD tools as well as on
# Linux (M15). These are the constructs that broke it there, or would pass
# there without checking anything; each is named with what to write instead.
class ScriptsPortabilityTest < ActiveSupport::TestCase
  SCRIPTS = %w[scripts/accept.sh scripts/docker-check.sh scripts/desktop-smoke.sh scripts/desktop-links.sh].map { Rails.root.join(it) }.freeze

  # Whole-line patterns: [regexp, why].
  FORBIDDEN = [
    [ /\[\[/, "[[ is bash 4 style; use [ ]" ],
    [ /\bmapfile\b|\breadarray\b|declare -A|\$\{\w+(,,|\^\^)/, "bash 4 only" ],
    [ /\bsed -i\b|\breadlink -f\b|\bdate -d\b|\bgrep -P\b|\bxargs -r\b|\btimeout \d|\bnproc\b|\/proc\//, "GNU or Linux only" ],
    [ /\bgrep\b[^|#]*\\\|/, "\\| in a basic grep pattern is GNU only (a negated grep then passes on macOS without checking): use grep -E 'a|b'" ]
  ].freeze

  test "no bash 4 syntax, GNU-only flag or Linux path" do
    SCRIPTS.each do |script|
      logical_lines(script).each do |number, line|
        next if line.lstrip.start_with?("#") || line.include?("compose exec") || line.include?("docker run") || line.include?("docker exec")

        FORBIDDEN.each { |pattern, why| assert_no_match pattern, line, "#{script.basename}:#{number}: #{why}" }
      end
    end
  end

  # A token, id or other made-up value can begin with "-" (a URL-safe token
  # does one time in 64), and grep then reads it as options: it printed its
  # version and the check failed (M15: the macOS run). A pattern that starts
  # with a value comes after -e (or --).
  test "no grep pattern that starts with a value without -e" do
    SCRIPTS.each do |script|
      logical_lines(script).each do |number, line|
        next if line.lstrip.start_with?("#")

        line.scan(/\bgrep((?:\s+-[A-Za-z]+)*)\s+"\$/) do |(flags)|
          assert_includes flags.split, "-e", "#{script.basename}:#{number}: put -e before a pattern that starts with a value"
        end
      end
    end
  end

  # Bash 3.2 mis-parses \" inside a double-quoted command substitution used
  # as an argument ("$(json POST p "{\"a\":1,\"b\":2}")"): the JSON's braces
  # end up unquoted and brace expansion splits it into several requests. An
  # assignment (got=$(...)) parses as written.
  test "no escaped double quote inside a quoted command substitution used as an argument" do
    SCRIPTS.each do |script|
      logical_lines(script).each do |number, line|
        next if line.lstrip.start_with?("#")

        at = 0
        while (at = line.index('"$(', at))
          close = closing(line, at + 3) or break
          inner = line[(at + 3)...close]
          assignment = at.positive? && line[at - 1] == "="
          assert(assignment || !inner.include?('\\"'), "#{script.basename}:#{number}: assign it first, got=$(...), then pass \"$got\"")
          at = close
        end
      end
    end
  end

  private
    # [line number, text] with backslash-continued lines joined.
    def logical_lines(script)
      lines = script.readlines
      joined = []
      number = 0
      while number < lines.size
        start = number
        text = lines[number].dup
        while text.end_with?("\\\n") && number + 1 < lines.size
          number += 1
          text = text.chomp.chomp("\\") + " " + lines[number]
        end
        joined << [ start + 1, text ]
        number += 1
      end
      joined
    end

    # The index of the ) closing the $( whose inside starts at index.
    def closing(text, index)
      depth, double, single = 1, false, false
      while index < text.size
        char = text[index]
        if char == "\\" && !single then index += 2; next end
        if single
          single = false if char == "'"
        elsif char == "'" && !double then single = true
        elsif char == '"' then double = !double
        elsif char == "$" && text[index + 1] == "(" then depth += 1; index += 1
        elsif char == ")" && !double
          depth -= 1
          return index if depth.zero?
        end
        index += 1
      end
      nil
    end
end
