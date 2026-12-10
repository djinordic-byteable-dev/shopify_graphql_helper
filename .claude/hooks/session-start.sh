#!/usr/bin/env bash
# SessionStart hook for Claude Code cloud sessions: Ruby and gems, so `bundle exec rake` (tests
# against test/support/fake_shopify.rb, then rubocop) works right away. Fails soft: a broken step
# is reported but never blocks the session. No secrets and no shop: nothing here talks to Shopify.
set -uo pipefail
[ "${CLAUDE_CODE_REMOTE:-}" = "true" ] || exit 0
cd "${CLAUDE_PROJECT_DIR:-$(dirname "$0")/../..}" || exit 0

step() {
  echo "session-start: $*"
  "$@" || { echo "session-start: FAILED: $* (session continues; run it by hand)" >&2; return 1; }
}

# The apps run Ruby 3.2 (CI also tests 3.3): use the newest installed 3.2.x, else what is on PATH.
RUBY_BIN="$(ls -d "${RBENV_ROOT:-/opt/rbenv}"/versions/3.2.*/bin 2>/dev/null | sort -V | tail -1)"
if [ -n "$RUBY_BIN" ] && [ -x "$RUBY_BIN/ruby" ]; then
  export PATH="$RUBY_BIN:$PATH"
fi
echo "session-start: $(ruby -v)"
# Later shell commands in the session get the same Ruby (also if a step below fails).
[ -n "${CLAUDE_ENV_FILE:-}" ] && [ -n "$RUBY_BIN" ] && echo "export PATH=\"$RUBY_BIN:\$PATH\"" >> "$CLAUDE_ENV_FILE"

step bundle config set --local path vendor/bundle >/dev/null
step bundle install --jobs 8 --quiet
exit 0
