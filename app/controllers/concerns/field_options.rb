module FieldOptions
  private
    # Options as sent (Fields::Shape refuses any that are not an object); a
    # form's choices arrive as text, one per line, with a color by name.
    def options_from(attributes, choices: attributes.key?(:choices_text))
      options = plain(attributes[:options])
      return options unless choices && (options.nil? || options.is_a?(Hash))

      (options || {}).merge("choices" => Field::Types::Choices.from_lines(attributes[:choices_text], attributes[:choice_colors]))
    end
end
