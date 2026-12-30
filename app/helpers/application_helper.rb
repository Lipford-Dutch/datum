module ApplicationHelper
  # A button that asks first (turbo_confirm: "…", in its form's data or its
  # own) comes disabled: the question is asked by script, and until it can be,
  # or where scripts do not run, the button does nothing. asks_controller.js
  # turns it on. autocomplete off: Firefox would keep a button on over a reload.
  # Every question is asked by such a button (test/helpers/application_helper_test.rb).
  def button_to(name = nil, options = nil, html_options = nil, &block)
    html = (block ? options : html_options)&.symbolize_keys
    asks = html&.dig(:form, :data, :turbo_confirm) || html&.dig(:data, :turbo_confirm)
    return super unless asks && !html[:disabled]

    data = (html[:data] || {}).symbolize_keys
    html.merge!(disabled: true, autocomplete: "off", data: { **data, controller: token_list(data[:controller], "asks") })
    block ? super(name, html, &block) : super(name, options, html)
  end

  # Up to two uppercase initials for the header avatar badge.
  def member_initials(member)
    parts = member.name.to_s.split
    return "?" if parts.empty?

    if parts.size > 1
      "#{parts.first[0]}#{parts.last[0]}".upcase
    else
      parts.first[0, 2].to_s.upcase
    end
  end
end
