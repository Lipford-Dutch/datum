# What the types datum sets share: a submitted value is refused, and a value
# never converts into one (a retype to one replaces every value).
module Field::Types::System
  extend ActiveSupport::Concern

  class_methods do
    def system? = true
  end

  def cast(_raw, row: nil) = invalid("is set by datum and cannot be changed")

  def convert(_value, from:) = nil
end
