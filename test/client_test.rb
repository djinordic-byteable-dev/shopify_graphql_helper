# frozen_string_literal: true

require 'test_helper'

class ClientTest < Test::Unit::TestCase
  include FakeShopifyTest

  SHOP_QUERY = ShopifyGraphqlHelper::Queries::ShopQuery.query

  def client
    ShopifyGraphqlHelper::Client.new(session)
  end

  test "query posts the document and variables to the shop's Admin GraphQL endpoint with its token" do
    @fake.stub_data('shop', { 'name' => 'Fake shop' })
    response = client.query(query: SHOP_QUERY, variables: { 'a' => 1 })

    assert_equal 200, response.code
    assert_equal 'Fake shop', response.body.dig('data', 'shop', 'name')
    request = @fake.only_request
    assert_equal [FakeShopify::SHOP, ShopifyAPI::Context.api_version, FakeShopify::TOKEN],
                 [request.shop, request.version, request.token]
    assert_equal [SHOP_QUERY, { 'a' => 1 }], [request.query, request.variables]
  end

  test "an unsupported version is served Shopify's oldest supported one, like the apps' 2025-04" do
    client.query(query: SHOP_QUERY)
    assert_equal Schemas.versions.first, @fake.only_request.served_version
  end

  test 'GraphQL errors come back in a 200 body and are returned, not raised' do
    response = client.query(query: '{ shop { noSuchField } }')

    assert_equal 200, response.code
    assert_match(/noSuchField/, response.body['errors'].first['message'])
  end

  test 'userErrors from a mutation are returned as data, not raised' do
    @fake.stub_data('collectionCreate',
                    { 'collection' => nil,
                      'userErrors' => [{ 'field' => ['title'], 'message' => "Title can't be blank" }] })
    response = client.query(query: ShopifyGraphqlHelper::Mutations::CollectionCreateMutation.mutation,
                            variables: { 'input' => { 'title' => '' } })

    assert_equal "Title can't be blank", response.body.dig('data', 'collectionCreate', 'userErrors', 0, 'message')
  end

  test 'an HTTP error is logged through Rails.logger and raised as a RuntimeError' do
    @fake.respond_next(status: 402, body: { errors: 'Unavailable Shop' })
    with_rails_logger do |log|
      error = assert_raise(RuntimeError) { client.query(query: SHOP_QUERY) }
      assert_match(/\AGraphQL Error: .*Unavailable Shop/, error.message)
      assert_match(/GraphQL Query Error: .*Unavailable Shop/, log.string)
    end
  end

  test 'a wrong access token is an HTTP error' do
    bad = ShopifyAPI::Auth::Session.new(shop: FakeShopify::SHOP, access_token: 'wrong')
    with_rails_logger do
      error = assert_raise(RuntimeError) { ShopifyGraphqlHelper::Client.new(bad).query(query: SHOP_QUERY) }
      assert_match(/Invalid API key or access token/, error.message)
    end
  end

  test '429 and 500 are tried once, not retried' do
    @fake.respond_next(status: 429, body: { errors: 'Throttled' }, headers: { 'Retry-After' => '0' })
    with_rails_logger { assert_raise(RuntimeError) { client.query(query: SHOP_QUERY) } }
    assert_equal 1, @fake.requests.size
  end

  test 'finding: outside Rails an HTTP error raises NameError for Rails, not the GraphQL error' do
    @fake.respond_next(status: 500, body: { errors: 'Internal error' })
    error = assert_raise(NameError) { client.query(query: SHOP_QUERY) }
    assert_equal :Rails, error.name
  end

  test 'finding: net_http_patch.rb refers to timeout constants Client does not define (it is not loaded)' do
    [:OPEN_TIMEOUT, :READ_TIMEOUT, :SSL_TIMEOUT].each do |name|
      assert_false ShopifyGraphqlHelper::Client.const_defined?(name), name
    end
    assert_false($LOADED_FEATURES.any? { |f| f.end_with?('shopify_graphql_helper/net_http_patch.rb') })
  end
end
