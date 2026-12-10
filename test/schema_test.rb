# frozen_string_literal: true

require 'test_helper'
require 'yaml'

# Every query and mutation the gem ships, checked against Shopify's own Admin schema for each
# saved version (test/schema). The apps ask for 2025-04, which Shopify no longer serves, so they
# get its oldest supported version: the oldest file there is what production runs today.
class SchemaTest < Test::Unit::TestCase
  include FakeShopifyTest

  # Tests named "finding: ..." pin known wrong behaviour; when you fix one, flip its assertion.
  KNOWN_INVALID = {
    # Removed from the Admin API in 2024-04; productVariantsBulkCreate replaces it.
    'ProductVariantCreateMutation' => /Field 'productVariantCreate' doesn't exist/,
    # originalSource.url is URL on MediaImage but String! on Video, under one response key. The
    # GraphQL spec forbids that; graphql-ruby only warns today and says it will become an error.
    'FilesQuery' => /Field 'url' has a return_type conflict/
  }.freeze

  test 'there is at least one saved schema' do
    assert_not_empty Schemas.versions
  end

  Schemas.versions.each do |version|
    test "every operation is valid against Admin API #{version}" do
      invalid = all_operations.filter_map do |name, document|
        next if KNOWN_INVALID.key?(name)

        errors = Schemas[version].validate(document).map(&:message)
        "#{name}: #{errors.join('; ')}" if errors.any?
      end
      assert_empty invalid, "invalid against #{version}:\n#{invalid.join("\n")}"
    end

    test "finding: ProductVariantCreateMutation and FilesQuery are not valid against Admin API #{version}" do
      KNOWN_INVALID.each do |name, error|
        document = all_operations.to_h.fetch(name)
        assert_match error, Schemas[version].validate(document).map(&:message).join("\n"), name
      end
    end

    test "deprecated fields in use against Admin API #{version} are the known ones" do
      found = all_operations.to_h.transform_values { |document| deprecations(version, document) }
      found.reject! { |_, list| list.empty? }
      file = File.join(Schemas::DIR, "known_deprecations-#{version}.yml")
      File.write(file, found.to_yaml) if ENV['UPDATE_DEPRECATIONS'] || !File.exist?(file)
      known = YAML.load_file(file)
      new_ones = found.to_h { |name, list| [name, list - known.fetch(name, [])] }.reject { |_, list| list.empty? }
      assert_empty new_ones, 'operations now use deprecated fields (Shopify removes them in a later version); ' \
                             'use the replacement, or run UPDATE_DEPRECATIONS=1 rake test to accept them'
    end
  end

  test 'every query and mutation class is reachable through QueryResolver' do
    resolver = ShopifyGraphqlHelper::QueryResolver
    shipped = classes(ShopifyGraphqlHelper::Queries) + classes(ShopifyGraphqlHelper::Mutations)
    unregistered = shipped - resolver::QUERIES.values - resolver::MUTATIONS.values
    assert_equal [ShopifyGraphqlHelper::Queries::MetafieldsQuery], unregistered,
                 'finding: MetafieldsQuery has no QueryResolver key (only usable as MetafieldsQuery.query)'
  end

  private

  # "Type.field (reason)" for every deprecated field or argument the document selects.
  def deprecations(version, document)
    query = GraphQL::Query.new(Schemas[version], document)
    GraphQL::Analysis.analyze_query(query, [DeprecationFinder]).first.uniq.sort
  end

  class DeprecationFinder < GraphQL::Analysis::Analyzer
    def initialize(query)
      super
      @found = []
    end

    def on_enter_field(_node, _parent, visitor)
      field = visitor.field_definition
      @found << "#{visitor.parent_type_definition.graphql_name}.#{field.graphql_name}" if field&.deprecation_reason
    end

    def on_enter_argument(_node, _parent, visitor)
      argument = visitor.argument_definition
      @found << "#{visitor.field_definition&.graphql_name}(#{argument.graphql_name})" if argument&.deprecation_reason
    end

    def result
      @found
    end
  end
end
