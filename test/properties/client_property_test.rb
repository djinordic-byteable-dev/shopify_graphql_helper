# frozen_string_literal: true

require 'test_helper'
require 'prop_check'

class ClientPropertyTest < Test::Unit::TestCase
  include FakeShopifyTest

  G = PropCheck::Generators
  RUNS = Integer(ENV.fetch('PROP_RUNS', 100))
  QUERY = ShopifyGraphqlHelper::Queries::ShopQuery.query

  def forall(*generators, &)
    PropCheck.forall(*generators).with_config(n_runs: RUNS).check(&)
  end

  test "any HTTP error status is logged once and raised as 'GraphQL Error: ' with Shopify's errors intact" do
    errors = G.one_of(G.printable_string, G.array(G.fixed_hash(message: G.printable_string), max: 3))
    with_rails_logger do |log|
      forall(G.choose(400..599), errors) do |status, shopify_errors|
        log.truncate(0)
        log.rewind
        before = @fake.requests.size
        @fake.respond_next(status: status, body: { errors: shopify_errors })

        error = assert_raise(RuntimeError) { ShopifyGraphqlHelper::Client.new(session).query(query: QUERY) }
        assert_equal before + 1, @fake.requests.size, 'tried once'
        assert error.message.start_with?('GraphQL Error: ')
        sent = JSON.parse(JSON.generate(shopify_errors))
        assert_equal sent, JSON.parse(error.message.delete_prefix('GraphQL Error: '))['errors']
        assert_equal 1, log.string.scan('GraphQL Query Error: ').size
      end
    end
  end

  test 'any data Shopify returns comes back unchanged' do
    value = G.one_of(G.printable_string, G.integer, G.boolean, G.nil)
    forall(G.hash_of(G.printable_ascii_string, value, max: 5)) do |shop|
      @fake.stub_data('shop', shop)
      body = ShopifyGraphqlHelper::Client.new(session).query(query: QUERY).body
      assert_equal JSON.parse(JSON.generate(shop)), body.dig('data', 'shop')
    end
  end
end
