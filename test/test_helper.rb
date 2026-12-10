# frozen_string_literal: true

$LOAD_PATH.unshift File.expand_path('../lib', __dir__)
require 'shopify_graphql_helper'

require 'logger'
require 'stringio'
require 'test-unit'
require 'webmock/test_unit'

require_relative 'support/schemas'
require_relative 'support/fake_shopify'

# No test may reach a real shop: every HTTP call goes to FakeShopify, anything else fails.
WebMock.disable_net_connect!

ShopifyAPI::Context.setup(
  api_key: 'fake-api-key',
  api_secret_key: 'fake-api-secret-not-real',
  host: 'https://app.example.test',
  scope: 'read_products',
  is_private: false,
  is_embedded: true,
  # The newest version the locked shopify_api knows. Shopify no longer serves it and falls forward
  # to its oldest supported version, as it does for the apps (they ask for 2025-04); FakeShopify
  # does the same with the snapshots in test/schema.
  api_version: ShopifyAPI::LATEST_SUPPORTED_ADMIN_VERSION,
  logger: Logger.new(StringIO.new)
)

module FakeShopifyTest
  def setup
    super
    @fake = FakeShopify.new
    stub_request(:any, /.*/).to_return { |request| @fake.call(request) }
  end

  def session
    ShopifyAPI::Auth::Session.new(shop: FakeShopify::SHOP, access_token: FakeShopify::TOKEN)
  end

  # Client#query logs through Rails.logger before it raises; the gem has no Rails of its own.
  def with_rails_logger
    log = StringIO.new
    logger = Logger.new(log)
    Object.const_set(:Rails, Module.new { define_singleton_method(:logger) { logger } })
    yield log
  ensure
    Object.send(:remove_const, :Rails) if Object.const_defined?(:Rails)
  end

  # Every operation the gem ships, registered in QueryResolver or not: [name, document].
  def all_operations
    classes(ShopifyGraphqlHelper::Queries).map { |c| [c.name.split('::').last, c.query] } +
      classes(ShopifyGraphqlHelper::Mutations).map { |c| [c.name.split('::').last, c.mutation] }
  end

  def classes(namespace)
    namespace.constants.map { |c| namespace.const_get(c) }
  end
end
