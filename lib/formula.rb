require "bigdecimal"
require "date"

# A spreadsheet-style formula language for datum fields: compile formula text
# against a table's fields, evaluate it for a row, and order formulas that read
# each other. Plain Ruby that takes data and returns data (ADR 0002).
module Formula
  # Formula text longer than this many characters is refused.
  MAX_LENGTH = 10_000
  # Brackets, function calls and minus signs may sit inside each other at most
  # this many levels deep, which keeps the parser and evaluator off the stack limit.
  MAX_DEPTH = 100
  # Division and AVERAGE keep this many significant digits; every other
  # operation on numbers is exact.
  DIVISION_DIGITS = 20
  # Text longer than this many characters, a step's or a result's, is refused
  # before it is joined (a long text field holds as much).
  MAX_TEXT = 100_000
  # How much one formula may read and make for one row: each step costs 1, and
  # each value it gives its size (its characters, or its items).
  MAX_WORK = 10_000_000
end

require_relative "formula/error"
require_relative "formula/failure"
require_relative "formula/syntax_error"
require_relative "formula/loop_error"
require_relative "formula/field"
require_relative "formula/token"
require_relative "formula/lexer"
require_relative "formula/nodes"
require_relative "formula/parser"
require_relative "formula/label"
require_relative "formula/values"
require_relative "formula/operators"
require_relative "formula/args"
require_relative "formula/functions"
require_relative "formula/functions/logic"
require_relative "formula/functions/numbers"
require_relative "formula/functions/text"
require_relative "formula/functions/dates"
require_relative "formula/types"
require_relative "formula/canonical"
require_relative "formula/rewrite"
require_relative "formula/evaluator"
require_relative "formula/compiled"
require_relative "formula/compiler"
require_relative "formula/graph"
require_relative "formula/row"

module Formula
  Functions::TABLE.freeze

  # Checks formula text against the table's fields and returns a Compiled
  # formula. Raises Formula::SyntaxError when the formula must be refused.
  def self.compile(text, fields:)
    Compiler.new(fields).compile(text)
  end

  # Turns stored (canonical) text back into text with the fields' current names.
  def self.display(canonical, fields:)
    Canonical.display(canonical, fields)
  end

  # Works out the formula fields of one row: all of them, or only those
  # affected by the field ids in `changed`. Returns { formula id => value }.
  def self.evaluate_row(values, formulas, changed: nil, now: Time.now)
    Row.evaluate(values, formulas, changed:, now:)
  end

  # The names of every function the language has, sorted.
  def self.functions
    Functions::TABLE.keys.sort
  end
end
