# AGENTS.md

## Commands
- **Cloud sessions**: `.claude/hooks/session-start.sh` picks the newest installed Ruby 3.2.x and
  installs the gems into `vendor/bundle` (fails soft; the log says which step).
- **Everything (the CI gate)**: `bundle exec rake` (tests, then RuboCop)
- **Test single file / line**: `bundle exec ruby -Itest test/client_test.rb [-n /pattern/]`
- **Lint**: `bundle exec rubocop` (old offenses are in `.rubocop_todo.yml`; don't add new ones)
- **Shopify schemas**: `bin/fetch-shopify-schema 2026-01 2026-10` (into `test/schema`),
  `bin/fetch-shopify-schema --dir tmp/schema supported` (every version Shopify serves now)

## Architecture
A library, not an app: GraphQL documents for Shopify's Admin API plus a thin client. The DJI
Rails apps load it from git (`gem "shopify_graphql_helper", git: ..., branch: "main"`) and are
locked to a revision in their `Gemfile.lock`, so a merge here reaches an app only when that app
runs `bundle update shopify_graphql_helper`.
- `lib/shopify_graphql_helper/queries/*.rb`, `mutations/*.rb`: one class per operation, a frozen
  `QUERY`/`MUTATION` string returned by `.query`/`.mutation`.
- `query_resolver.rb`: `execute_query(key, variables)` / `execute_mutation(key, variables)` look
  the key up in `QUERIES`/`MUTATIONS` and send the document through `Client`.
- `client.rb`: `ShopifyAPI::Clients::Graphql::Admin` with the app's session; an HTTP error is
  logged with `Rails.logger` and re-raised as `RuntimeError "GraphQL Error: ..."`. GraphQL errors
  and `userErrors` come back in the 200 body and are not raised: callers check them.
- `net_http_patch.rb` is not loaded (its constants don't exist).
- The API version is the app's (`ShopifyAPI::Context`), not the gem's. The apps ask for 2025-04,
  which Shopify no longer serves, so they get its oldest supported version.

## Code Style
- Ruby >= 3.0 (apps run 3.2); single quotes; `# frozen_string_literal: true` in every Ruby file.
- The public API is the class names, the resolver keys and what each document selects. Apps are
  locked to a revision, but don't rename or drop any of them without checking every app.

## Testing without production
Never against a real shop, real tokens or customer data. Tests run against
`test/support/fake_shopify.rb` (WebMock routes every HTTP call there; anything else fails):
it checks the token, validates each document and its variables against Shopify's real Admin
schema for the version it serves (`test/schema/admin-*.graphql`, fetched without a shop), answers
schema errors the way Shopify does (HTTP 200 + `errors`), and returns data you stub with
`@fake.stub_data("orders", {...})`; `@fake.respond_next(status: 500, ...)` forces an HTTP error.
- **Before pushing**: `bundle exec rake`.
- **Schema tests** (`test/schema_test.rb`): every query and mutation must be valid against every
  saved version, and may use only the deprecated fields listed in
  `test/schema/known_deprecations-<version>.yml`. Adding or changing a document? It is checked
  automatically. New deprecated field on purpose: `UPDATE_DEPRECATIONS=1 bundle exec rake test`.
  Keep `test/schema` at Shopify's oldest supported version (what the apps get) and the newest
  stable one; CI's weekly `shopify-versions` job runs the tests against every served version
  (versions without their own list are held to all saved lists together).
- **Tests named "finding: ..."** pin known wrong behaviour; when you fix one, flip its assertion.
- **Property tests** (`test/properties`, prop_check: Ruby's fast-check): generated inputs, shrunk
  to the smallest failure. `PROP_RUNS=1000` for a longer run.
- **Model checking** (everystate), **e2e** and **UI exploration** (Bombadil): not set up. The gem
  has no state of its own and no UI; the apps' own suites cover the flows that use it.

## Nothing leaves the machine
Tests never call an outside service: not Shopify, not any other API, not an AI model. Everything
outside the gem is faked. `test/test_helper.rb` holds this with `WebMock.disable_net_connect!`
(no localhost exception), and `FakeShopifyTest` routes every host to `FakeShopify`, which answers
404 to anything that isn't `https://<name>.myshopify.com/admin/api/<version>/graphql.json`.
`test/no_external_calls_test.rb` fails if either is loosened (it uses `.invalid` hosts, so even a
loosened guard sends nothing). WebMock covers the HTTP clients it patches (Net::HTTP, which
`shopify_api` uses); a raw socket or an unpatched client would not be caught, so don't add one.
Need a new outside service? Extend the fake, don't allow the host.
The only network call in the repo's tooling is `bin/fetch-shopify-schema` (Shopify's public
schema, no shop, no token), run by hand or by CI's weekly job before the tests, never by them.

## Writing a test
Rules that keep a test honest (from e2e.com's guide for agent-written tests, adapted to a library):
- **One behaviour per test**, named for what broke: "userErrors come back as data, not raised",
  not "client works".
- **Act, then check.** Call the gem once, then assert on the result and on `@fake.requests`; don't
  interleave more calls between assertions about the same request.
- **An end state the start can't show.** Stub values a no-op or a default can't produce (not
  `nil`, `[]`, `0` or the fake's empty answer), so a test passes only if the gem did the work.
- **Second item, first unchanged.** When a test picks one item from a list (an edge, a variant,
  a resolver key), stub at least two, pick the one that isn't first, and check the other one too.
- **Scope to the request.** Assert on the exact request the call made (`@fake.only_request`, its
  query, variables, version and token), not on "some request was made".
- **Prove it at the fake** where the promise is about what reaches Shopify: the document and
  variables `@fake.requests` recorded, validated against the schema, not only the return value.
- **Runs alone, twice.** Each test sets up its own fake and stubs and passes when run on its own,
  again: `bundle exec ruby -Itest test/<file>_test.rb -n /<name>/` twice in a row. No state in
  constants or globals that outlives the test (see `with_rails_logger`, which removes `Rails`).
