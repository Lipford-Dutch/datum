module Datum
  # The member commands read the password before loading Rails.
  module PasswordInput
    def self.read(input, prompt)
      return input.gets.to_s.chomp unless input.tty?

      require "io/console"
      input.getpass(prompt)
    end
  end
end
