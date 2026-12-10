# frozen_string_literal: true

require 'graphql'

# Shopify Admin GraphQL schemas saved by bin/fetch-shopify-schema (descriptions dropped).
# SHOPIFY_SCHEMA_DIR points elsewhere, e.g. at freshly fetched versions in the scheduled CI job.
module Schemas
  DIR = ENV.fetch('SHOPIFY_SCHEMA_DIR', File.expand_path('../schema', __dir__))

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

  # What Shopify serves for a requested version: that version if supported, else (older or
  # unknown) the oldest supported one. Newer than every snapshot: the newest snapshot.
  def self.served(version)
    return version if versions.include?(version)
    return versions.last if version == 'unstable' || version > versions.last

    versions.first
  end
end
