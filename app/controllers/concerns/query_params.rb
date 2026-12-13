# Filters and sorts sent as JSON query parameters (or JSON body arrays),
# overriding a view's saved filters and sorts for private filtering and sorting.
module QueryParams
  extend ActiveSupport::Concern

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

    def view_query_overrides(view)
      {
        filters: params.key?(:filters) ? query_list_param(:filters) : view.filters,
        sorts: params.key?(:sorts) ? query_list_param(:sorts) : view.sorts
      }
    end
end
