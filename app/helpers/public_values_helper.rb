# How a value reads on a public page (#103): as the grid shows it, drawn on
# the server, with no script. A select's choices are chips in their colours,
# dates and numbers are written as the grid writes them ("Feb 8, 2027",
# "$5,100.00"), a checkbox is a mark, a web or email address a link that
# passes nothing on, files are names that download through the link, and
# linked rows are plain chips, never links: a public link opens no row of
# another table. Links, lookups, rollups and formulas are read through
# Computed::Reading, as for any reader; one this reader may not see reads
# as nothing here (the page says so once).
module PublicValuesHelper
  # field's value in row, as HTML. reading: a Computed::Reading of row's block.
  def public_value(field, row, reading)
    if field.link? then public_link_chips(reading.json(field, row))
    elsif field.type == "lookup" then public_lookup(field, reading.json(field, row))
    elsif field.computed? then public_computed(field, reading.json(field, row))
    else public_plain(field, field.value_type.read(row))
    end
  end

  # A stored value of field, as the grid shows it (a group's heading too).
  def public_plain(field, value)
    type = field.value_type
    return public_check(value == true) if field.type == "checkbox" # a box, ticked or not, as the grid draws it
    return "" if value.nil? || value == [] || value == ""

    case field.type
    when "single_select", "multi_select" then choice_chips(field, value)
    when "date" then public_date(value)
    when "created_time", "updated_time" then public_date(value.is_a?(String) ? value : value.utc.iso8601)
    when "url", "email" then public_address(field, value)
    when "attachment" then public_files(type.blobs(value))
    when "person", "link" then "" # never shown through a public link
    else type.format(value)
    end
  end

  # "Feb 8, 2027", or with a time on the workspace's clock "Feb 8, 2027, 2:02 PM".
  def public_date(value)
    text = value.to_s
    return Date.iso8601(text).strftime("%b %-d, %Y") if text.match?(/\A\d{4}-\d{2}-\d{2}\z/)

    Clock.local(text).strftime("%b %-d, %Y, %-l:%M %p")
  rescue ArgumentError, Date::Error
    text
  end

  # Whether field's cells line up as numbers.
  def public_number?(field)
    type = field.computed? ? field.value_type.shown_as : field.value_type
    type.is_a?(Field::Types::Number) || type.is_a?(Field::Types::Autonumber)
  end

  private
    def public_check(value)
      safe_join([ tag.span(class: value ? "grid-check grid-check--ticked" : "grid-check", aria: { hidden: true }),
        tag.span(value ? "Ticked" : "Not ticked", class: "visually-hidden") ])
    end

    def public_address(field, value)
      address = value_address(field, value)
      address ? link_to(value, address, rel: "noopener nofollow noreferrer", target: ("_blank" if field.type == "url")) : value
    end

    def public_files(blobs)
      safe_join(blobs.map do |blob|
        link_to blob.filename.to_s, public_file_path(blob.signed_id, token: params[:token], disposition: "attachment"),
          class: "file-link", rel: "noopener nofollow"
      end, " ")
    end

    # Linked rows' names as plain chips, and how many more there are.
    def public_link_chips(value)
      return "" unless value.is_a?(Hash) && value["rows"]

      chips = value["rows"].map { tag.span(it["title"].presence || "Untitled", class: "chip chip--link") }
      chips << tag.span("#{value["more"]} more", class: "muted label") if value["more"].to_i.positive?
      safe_join(chips, " ")
    end

    # Each looked-up value as its own field shows it; a value of a kind that
    # does not show alone (a link's ids) by the lookup's own text.
    def public_lookup(field, value)
      return "" if value.nil? || (value.is_a?(Hash) && value.key?("hidden"))
      return "Error" if field.value_type.error?(value)

      target = field.value_type.target_field
      items = Array(value).reject { it.is_a?(Hash) && it.key?("more") }
      more = Array(value).find { it.is_a?(Hash) && it.key?("more") }
      # Another table's files are named, never offered: the link serves only its own.
      shown = if target.nil? || target.link? || target.computed? || target.type.in?(%w[person attachment])
        [ field.value_type.format(items) ]
      else
        items.map { public_plain(target, it) }
      end
      shown << tag.span("#{more["more"]} more", class: "muted label") if more
      safe_join(shown.reject(&:blank?), ", ")
    end

    def public_computed(field, value)
      type = field.value_type
      return "" if value.nil? || (value.is_a?(Hash) && value.key?("hidden"))
      return "Error" if type.error?(value)

      type.shown_as ? public_plain(type.shown_as.field, value) : type.format(value)
    end
end
