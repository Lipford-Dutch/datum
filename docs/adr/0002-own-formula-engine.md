# The formula engine is written here, not taken from a library

Decided on 2026-11-29. Formulas are parsed, evaluated and recalculated by a
plain Ruby library that lives in this repo and knows nothing about Rails or
datum's models, so another app can load it. Existing expression gems would be
quicker, but writing the parser, evaluator and dependency graph is one of the
reasons this project exists, and owning it lets the language and its error
messages be designed for people who are not programmers.

## Consequences

- The engine takes field values and definitions as plain data and returns
  values and errors. It never touches the database.
- It needs its own thorough tests, since nothing upstream has tested it for us.
