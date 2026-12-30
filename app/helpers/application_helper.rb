module ApplicationHelper
  # A button that asks first (form: { data: { turbo_confirm: "…" } }) comes
  # disabled: the question is asked by script, and until it can be, or where
  # scripts do not run, the button does nothing. asks_controller.js turns it
  # on. autocomplete off: Firefox would keep a button on over a reload.
  def button_to(name = nil, options = nil, html_options = nil, &block)
    html = (block ? options : html_options)&.symbolize_keys
    return super unless html&.dig(:form, :data, :turbo_confirm) && !html[:disabled]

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
