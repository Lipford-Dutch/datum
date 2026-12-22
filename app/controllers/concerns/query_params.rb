# Filters and sorts sent as JSON query parameters (or JSON body arrays),
# overriding a view's saved filters and sorts for private filtering and sorting.
module QueryParams
  extend ActiveSupport::Concern

  # #102: what a member may change of a view for themselves alone and send
  # with a read of it (row height, widths and frozen fields change nothing read).
  PRIVATE = %w[filters sorts group_by summaries hidden_fields field_order].freeze

  private
    # Filters and sorts come as JSON text in the query string or a JSON list;
    # anything that is not a list of objects is refused by Rows::Query with a sentence.
    def query_list_param(name)
      given = params[name]
      return [] if given.blank?
      return given.map { plain(it) } if given.is_a?(Array)

      JSON.parse(given.to_s)
    rescue JSON::ParserError
      raise Rows::Query::Invalid, [ "#{name.to_s.capitalize} must be JSON: a list of objects." ]
    end

    # A group or summaries: JSON text in the query string or an object ("null": none).
    def query_object_param(name)
      given = plain(params[name])
      return given unless given.is_a?(String)

      given.blank? ? nil : JSON.parse(given)
    rescue JSON::ParserError
      raise Rows::Query::Invalid, [ "#{name.to_s.humanize} must be JSON: an object." ]
    end

    # The view as this member has it (#102): an unsaved, read-only copy with
    # the private settings sent applied, checked as saving them would check
    # them. Refuses only what the private settings add (Rows::Query::Invalid);
    # the view itself never changes.
    def private_view(view)
      sent = PRIVATE.select { params.key?(it) }
      return view if sent.empty?

      copy = view.dup
      copy.assign_attributes(sent.to_h { [ it, it.in?(%w[group_by summaries]) ? query_object_param(it) : query_list_param(it) ] })
      copy.summaries = {} unless copy.summaries.is_a?(Hash)
      unless copy.valid?
        added = copy.errors.full_messages - view.dup.tap(&:valid?).errors.full_messages
        raise Rows::Query::Invalid, added.map { it.end_with?(".") ? it : "#{it}." } if added.any?
      end
      copy.readonly!
      copy
    end

    def view_query_overrides(view)
      view = private_view(view)
      { filters: view.filters, sorts: view.sorts }
    end
end
