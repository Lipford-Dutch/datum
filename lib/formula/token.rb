module Formula
  # One piece of formula text. `start` and `stop` are character indexes
  # (stop is exclusive); `value` is the number, text, name or operator.
  Token = Data.define(:type, :value, :start, :stop) do
    # Where the token starts, counting characters from 1.
    def position
      start + 1
    end
  end
end
