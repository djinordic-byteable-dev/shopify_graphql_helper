# frozen_string_literal: true

require 'net/http'
require 'test_helper'

# The rule in AGENTS.md "Nothing leaves the machine", held by test_helper.rb: these fail if
# someone loosens WebMock there. The hosts can't resolve (.invalid, RFC 2606) or are local, so
# even a loosened guard sends nothing anywhere.
class NoExternalCallsTest < Test::Unit::TestCase
  OUTSIDE = URI('https://ai-model.invalid/v1/responses')
  LOCAL = [URI('http://localhost:9/'), URI('http://127.0.0.1:9/')].freeze

  def post(uri)
    Net::HTTP.post(uri, '{}', 'Content-Type' => 'application/json')
  end

  test 'without the fake, a request to an outside host is refused by WebMock' do
    assert_raise(WebMock::NetConnectNotAllowedError) { post(OUTSIDE) }
  end

  test 'without the fake, localhost is refused too (no allow_localhost)' do
    LOCAL.each { |uri| assert_raise(WebMock::NetConnectNotAllowedError, uri.to_s) { post(uri) } }
  end

  class WithFake < Test::Unit::TestCase
    include FakeShopifyTest

    test 'with the fake, a request to an outside host gets the fake 404, not a shop answer' do
      response = Net::HTTP.post(OUTSIDE, '{}', 'Content-Type' => 'application/json')

      assert_equal ['404', { 'errors' => 'Not Found' }], [response.code, JSON.parse(response.body)]
    end

    test "with the fake, an Admin GraphQL path on a host that isn't *.myshopify.com gets the fake 404" do
      uri = URI("https://shop.example.invalid/admin/api/#{ShopifyAPI::Context.api_version}/graphql.json")
      response = Net::HTTP.post(uri, { query: '{ shop { name } }' }.to_json,
                                'Content-Type' => 'application/json', 'X-Shopify-Access-Token' => FakeShopify::TOKEN)

      assert_equal ['404', []], [response.code, @fake.requests]
    end
  end
end
