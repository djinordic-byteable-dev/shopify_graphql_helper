# frozen_string_literal: true

require 'test_helper'
require 'prop_check'

# Property tests with prop_check (Ruby's counterpart to fast-check): each property runs on many
# generated inputs and shrinks a failure to the smallest input that breaks it.
class QueryResolverPropertyTest < Test::Unit::TestCase
  include FakeShopifyTest

  G = PropCheck::Generators
  RUNS = Integer(ENV.fetch('PROP_RUNS', 100))
  RESOLVER = ShopifyGraphqlHelper::QueryResolver

  OPERATIONS = RESOLVER::QUERIES.map { |key, klass| [:execute_query, key, klass.query] } +
               RESOLVER::MUTATIONS.map { |key, klass| [:execute_mutation, key, klass.mutation] }
  OPERATION = G.one_of(*OPERATIONS.map { |op| G.constant(op) })

  # JSON values as callers build them: text (any Unicode), numbers, booleans, null, lists, objects.
  SCALAR = G.one_of(G.printable_string, G.integer, G.real_float, G.boolean, G.nil)
  VALUE = G.one_of(SCALAR, G.array(SCALAR, max: 4), G.hash_of(G.printable_string, SCALAR, max: 4))
  VARIABLES = G.hash_of(G.one_of(G.printable_ascii_string, G.simple_symbol), VALUE, max: 6)

  def forall(*generators, &)
    PropCheck.forall(*generators).with_config(n_runs: RUNS).check(&)
  end

  test 'any registered operation sends exactly its document, and the variables unchanged' do
    forall(OPERATION, VARIABLES) do |(method, key, document), variables|
      before = @fake.requests.size
      resolver = RESOLVER.new(session)
      resolver.public_send(method, key, variables)

      assert_equal before + 1, @fake.requests.size
      assert_equal document, @fake.requests.last.query
      assert_equal JSON.parse(JSON.generate(variables)), @fake.requests.last.variables
    end
  end

  test 'any key that is not registered raises ArgumentError and sends nothing' do
    registered = RESOLVER::QUERIES.keys + RESOLVER::MUTATIONS.keys
    key = G.one_of(G.simple_symbol, G.printable_ascii_string, G.one_of(*registered.map { |k| G.constant(k.to_s) }))
    forall(G.one_of(G.constant(:execute_query), G.constant(:execute_mutation)), key) do |method, name|
      next if (method == :execute_query ? RESOLVER::QUERIES : RESOLVER::MUTATIONS).key?(name)

      assert_raise(ArgumentError) { RESOLVER.new(session).public_send(method, name) }
      assert_empty @fake.requests
    end
  end
end
