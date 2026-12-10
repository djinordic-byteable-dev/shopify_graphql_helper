# frozen_string_literal: true

require 'graphql'
require 'yaml'

# Shopify Admin GraphQL schemas saved by bin/fetch-shopify-schema (descriptions dropped).
# SHOPIFY_SCHEMA_DIR points elsewhere, e.g. at freshly fetched versions in the scheduled CI job.
module Schemas
  SAVED = File.expand_path('../schema', __dir__)
  DIR = ENV.fetch('SHOPIFY_SCHEMA_DIR', SAVED)

  def self.versions
    @versions ||= Dir[File.join(DIR, 'admin-*.graphql')].map { |f| File.basename(f)[/admin-(.+)\.graphql/, 1] }.sort
  end

  def self.[](version)
    @schemas ||= {}
    @schemas[version] ||= begin
      schema = GraphQL::Schema.from_definition(File.read(File.join(DIR, "admin-#{version}.graphql")))
      # Field conflicts are errors (as the GraphQL spec says), not just a log warning.
      schema.allow_legacy_invalid_return_type_conflicts(false)
      schema
    end
  end

  # What Shopify serves for a requested version: that version, or (unsupported) the next one it
  # does serve; here the nearest saved version at or after it. Newer or "unstable": the newest.
  def self.served(version)
    versions.find { |v| v >= version } || versions.last
  end

  # Operation name -> deprecated fields it may use: the version's own list if there is one, else
  # every saved list together (a version fetched by the weekly CI job has none of its own).
  def self.known_deprecations(version)
    own = File.join(DIR, "known_deprecations-#{version}.yml")
    lists = File.exist?(own) ? [own] : Dir[File.join(SAVED, 'known_deprecations-*.yml')]
    lists.map { |file| YAML.load_file(file) }.reduce({}) { |all, list| all.merge(list) { |_, a, b| a | b } }
  end

  def self.save_deprecations(version, found)
    File.write(File.join(DIR, "known_deprecations-#{version}.yml"), found.to_yaml)
  end
end
