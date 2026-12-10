# frozen_string_literal: true

require 'test_helper'

class QueryResolverTest < Test::Unit::TestCase
  include FakeShopifyTest

  RESOLVER = ShopifyGraphqlHelper::QueryResolver

  def resolver
    RESOLVER.new(session)
  end

  test "execute_query sends the query's document with the default variables" do
    resolver.execute_query(:shop)

    request = @fake.only_request
    assert_equal ShopifyGraphqlHelper::Queries::ShopQuery.query, request.query
    assert_equal({ 'numProducts' => 250, 'numOrders' => 250, 'cursor' => nil }, request.variables)
  end

  test "execute_mutation sends the mutation's document with empty variables by default" do
    resolver.execute_mutation(:publish_collection)

    request = @fake.only_request
    assert_equal ShopifyGraphqlHelper::Mutations::PublishCollectionMutation.mutation, request.query
    assert_equal({}, request.variables)
  end

  test 'every registered key sends exactly its own document' do
    RESOLVER::QUERIES.each { |key, klass| assert_sends(klass.query) { resolver.execute_query(key, {}) } }
    RESOLVER::MUTATIONS.each { |key, klass| assert_sends(klass.mutation) { resolver.execute_mutation(key, {}) } }
  end

  test 'an unknown key raises ArgumentError and sends nothing' do
    assert_raise_message('Unknown query key: nope') { resolver.execute_query(:nope) }
    assert_raise_message('Unknown mutation key: shop') { resolver.execute_mutation(:shop) }
    assert_raise(ArgumentError) { resolver.execute_query('shop') } # keys are symbols
    assert_empty @fake.requests
  end

  test 'the resolver builds one client per instance' do
    created = 0
    original = ShopifyGraphqlHelper::Client.method(:new)
    ShopifyGraphqlHelper::Client.define_singleton_method(:new) { |*args| (created += 1) && original.call(*args) }
    instance = resolver
    instance.execute_query(:shop)
    instance.execute_mutation(:publish_collection)
    assert_equal [1, 2], [created, @fake.requests.size]
  ensure
    ShopifyGraphqlHelper::Client.singleton_class.send(:remove_method, :new)
  end

  test 'paging through search_orders follows endCursor until hasNextPage is false' do
    pages = [%w[1 2], %w[3]]
    seen = []
    cursor = nil
    loop do
      ids = pages.shift
      @fake.stub_data('orders', { 'edges' => ids.map { |id| { 'node' => { 'id' => id } } },
                                  'pageInfo' => { 'hasNextPage' => pages.any?, 'endCursor' => "c#{ids.last}" } })
      body = resolver.execute_query(:search_orders, { query: 'created_at:>2026-01-01', first: 2, after: cursor }).body
      assert_nil body['errors']
      seen += body.dig('data', 'orders', 'edges').map { |e| e.dig('node', 'id') }
      break unless body.dig('data', 'orders', 'pageInfo', 'hasNextPage')

      cursor = body.dig('data', 'orders', 'pageInfo', 'endCursor')
    end
    assert_equal %w[1 2 3], seen
    assert_equal([nil, 'c2'], @fake.requests.map { |r| r.variables['after'] })
  end

  private

  def assert_sends(document)
    before = @fake.requests.size
    yield
    assert_equal before + 1, @fake.requests.size
    assert_equal document, @fake.requests.last.query
  end
end
