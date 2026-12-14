# frozen_string_literal: true

require 'net/http'
require 'test_helper'

# The rule in AGENTS.md "Nothing leaves the machine", held by test_helper.rb: these fail if
# someone loosens WebMock there.
class NoExternalCallsTest < Test::Unit::TestCase
  OTHER_HOST = URI('https://api.openai.com/v1/responses')

  test 'without the fake, a request to any host is refused before it leaves' do
    assert_raise(WebMock::NetConnectNotAllowedError) do
      Net::HTTP.post(OTHER_HOST, '{}', 'Content-Type' => 'application/json')
    end
  end

  class WithFake < Test::Unit::TestCase
    include FakeShopifyTest

    test 'with the fake, a request to another host is answered 404 by the fake and not sent' do
      response = Net::HTTP.post(OTHER_HOST, '{}', 'Content-Type' => 'application/json')

      assert_equal ['404', { 'errors' => 'Not Found' }], [response.code, JSON.parse(response.body)]
      assert_equal [], @fake.requests
    end
  end
end
