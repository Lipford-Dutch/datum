# GET /api/v1/openapi.json — OpenAPI 3.1 schema for /api/v1.
class Api::V1::OpenapisController < Api::V1::BaseController
  def show
    query.only!(%w[])
    render json: Api::Openapi.new(base_url: request.base_url).document
  end
end
