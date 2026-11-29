module Formula
  # Carries an Error value up through the evaluator to the nearest IFERROR,
  # or to `evaluate`, which returns it. Never escapes the library.
  class Failure < StandardError
    attr_reader :error

    def initialize(error)
      super(error.message)
      @error = error
    end
  end
end
