# frozen_string_literal: true

source "https://rubygems.org"

# Specify your gem's dependencies in shopify_graphql_helper.gemspec
gemspec

gem "rake", "~> 13.0"

gem "test-unit", "~> 3.0"

gem "rubocop", "~> 1.21"

# Test-only tooling (not part of the gem; apps that use the gem never load these).
gem "graphql", "~> 2.6"    # parses the queries and checks them against Shopify's schema
gem "prop_check", "~> 1.0" # property tests (Ruby's fast-check)
gem "webmock", "~> 5.0"    # routes Shopify HTTP calls to test/support/fake_shopify.rb
