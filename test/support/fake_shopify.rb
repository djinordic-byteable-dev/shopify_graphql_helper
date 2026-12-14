# frozen_string_literal: true

require 'json'

# A fake of Shopify's Admin GraphQL endpoint for tests (WebMock routes every request here).
# Like Shopify it checks the access token, checks each document and its variables against the
# schema of the version it serves (test/schema), answers schema errors with HTTP 200 and an
# "errors" list, and falls forward from unsupported versions. Data comes from `stub_data`;
# root fields without a stub are null. `respond_next` forces the next HTTP response.
class FakeShopify
  SHOP = 'fake-shop.myshopify.com'
  TOKEN = 'fake-token-not-real'
  BAD_TOKEN = '[API] Invalid API key or access token (unrecognized login or wrong password)'
  PATH = %r{\Ahttps://(?<shop>[^/.]+\.myshopify\.com)/admin/api/(?<version>[^/]+)/graphql\.json\z}

  Request = Struct.new(:shop, :version, :served_version, :token, :query, :variables, keyword_init: true)

  attr_reader :requests

  def initialize
    @requests = []
    @data = {}
    @forced = []
  end

  def only_request
    raise "expected exactly one request, got #{@requests.size}" unless @requests.size == 1

    @requests.first
  end

  def stub_data(root_field, value)
    @data[root_field.to_s] = value
  end

  def respond_next(status:, body: {}, headers: {})
    @forced << { status: status, body: body, headers: headers }
  end

  # WebMock::RequestSignature -> WebMock response hash
  def call(request)
    received = parse(request)
    return json(404, { errors: 'Not Found' }) unless received

    @requests << received
    return json(401, { errors: BAD_TOKEN }) unless received.token == TOKEN
    return forced(@forced.shift) if @forced.any?

    answer(received)
  end

  private

  def parse(request)
    match = PATH.match(request.uri.normalize.to_s.sub(':443/', '/'))
    return unless match && request.method == :post

    record(match, request.headers['X-Shopify-Access-Token'], JSON.parse(request.body))
  end

  def record(match, token, payload)
    Request.new(shop: match[:shop], version: match[:version], served_version: Schemas.served(match[:version]),
                token: token, query: payload['query'], variables: payload['variables'])
  end

  def answer(record)
    query = GraphQL::Query.new(Schemas[record.served_version], record.query, variables: record.variables || {})
    errors = query.static_errors
    return json(200, { errors: errors.map { |e| { message: e.message } } }) if errors.any?

    json(200, { data: root_data(query), extensions: { cost: { requestedQueryCost: 1 } } })
  end

  # The stubbed value (or null) for each root field the operation selects, under its alias if any.
  def root_data(query)
    fields = query.selected_operation.selections.grep(GraphQL::Language::Nodes::Field) # no fragments at the root
    keys = fields.map { |f| f.alias || f.name }
    keys.to_h { |key| [key, @data[key]] }
  end

  def forced(response)
    json(response[:status], response[:body], response[:headers])
  end

  def json(status, body, headers = {})
    { status: status, body: body.is_a?(String) ? body : JSON.generate(body),
      headers: { 'Content-Type' => 'application/json' }.merge(headers) }
  end
end
