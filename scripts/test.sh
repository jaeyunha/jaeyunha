#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PASS=0
FAIL=0

assert_ok() {
  local name="$1"
  shift
  if "$@"; then
    echo "PASS: $name"
    PASS=$((PASS + 1))
  else
    echo "FAIL: $name" >&2
    FAIL=$((FAIL + 1))
  fi
}

assert_fail() {
  local name="$1"
  shift
  if "$@" >/dev/null 2>&1; then
    echo "FAIL: $name" >&2
    FAIL=$((FAIL + 1))
  else
    echo "PASS: $name"
    PASS=$((PASS + 1))
  fi
}

is_png() {
  local file="$1"
  [ -s "$file" ] || return 1
  local magic
  magic="$(od -An -tx1 -N8 "$file" | tr -d ' \n')"
  [ "$magic" = "89504e470d0a1a0a" ]
}

# 1. README points to the committed PNG instead of the slow git-wrapped API URL.
assert_ok "README points to ./assets/wrapped-card.png" \
  grep -Fq '[![My 2026 GitHub Wrapped](./assets/wrapped-card.png)](https://git-wrapped.com/profiles/jaeyunha)' "$REPO_ROOT/README.md"

assert_fail "README does not embed the live git-wrapped API URL" \
  grep -Fq "https://git-wrapped.com/api/github/wrapped-card" "$REPO_ROOT/README.md"

# 2. Cached PNG is committed and valid.
assert_ok "assets/wrapped-card.png exists and is a valid PNG" \
  is_png "$REPO_ROOT/assets/wrapped-card.png"

# 3. Scheduled daily workflow exists and is configured properly.
WORKFLOW="$REPO_ROOT/.github/workflows/update-wrapped-card.yml"
assert_ok "workflow file exists" test -f "$WORKFLOW"
assert_ok "workflow has daily cron schedule" grep -Eq 'cron:[[:space:]]*['"'"'"]?[0-9]+[[:space:]]+[0-9]+[[:space:]]+\*[[:space:]]+\*[[:space:]]+\*' "$WORKFLOW"
assert_ok "workflow has workflow_dispatch trigger" grep -Fq 'workflow_dispatch:' "$WORKFLOW"
assert_ok "workflow grants contents: write" grep -Fq 'contents: write' "$WORKFLOW"
assert_ok "workflow calls scripts/update-wrapped-card.sh" grep -Fq 'scripts/update-wrapped-card.sh' "$WORKFLOW"
assert_ok "workflow checks for diff before committing" grep -Fq 'git diff --quiet' "$WORKFLOW"

# 4. Functional tests for scripts/update-wrapped-card.sh (offline via file:// URLs).
SCRIPT="$REPO_ROOT/scripts/update-wrapped-card.sh"
assert_ok "update script exists and is executable" test -x "$SCRIPT"

if [ -x "$SCRIPT" ]; then
  TMPDIR_TEST="$(mktemp -d)"
  trap 'rm -rf "$TMPDIR_TEST"' EXIT

  # Minimal valid PNG byte sequences (8-byte PNG signature + dummy payload).
  printf '\x89PNG\r\n\x1a\nVERSION1_PAYLOAD' > "$TMPDIR_TEST/v1.png"
  printf '\x89PNG\r\n\x1a\nVERSION2_PAYLOAD' > "$TMPDIR_TEST/v2.png"
  printf '<html><body>502 Bad Gateway</body></html>' > "$TMPDIR_TEST/error.html"
  OUT="$TMPDIR_TEST/out/wrapped-card.png"

  assert_ok "script downloads valid PNG to output path" \
    env WRAPPED_CARD_URL="file://$TMPDIR_TEST/v1.png" OUTPUT_PATH="$OUT" "$SCRIPT"
  assert_ok "downloaded PNG matches v1" cmp -s "$TMPDIR_TEST/v1.png" "$OUT"

  assert_ok "script succeeds cleanly when PNG is unchanged" \
    env WRAPPED_CARD_URL="file://$TMPDIR_TEST/v1.png" OUTPUT_PATH="$OUT" "$SCRIPT"
  assert_ok "unchanged PNG still matches v1" cmp -s "$TMPDIR_TEST/v1.png" "$OUT"

  assert_ok "script updates output when PNG changes" \
    env WRAPPED_CARD_URL="file://$TMPDIR_TEST/v2.png" OUTPUT_PATH="$OUT" "$SCRIPT"
  assert_ok "updated PNG matches v2" cmp -s "$TMPDIR_TEST/v2.png" "$OUT"

  assert_fail "script rejects non-PNG response" \
    env WRAPPED_CARD_URL="file://$TMPDIR_TEST/error.html" OUTPUT_PATH="$OUT" "$SCRIPT"
  assert_ok "existing valid PNG is preserved after non-PNG response" cmp -s "$TMPDIR_TEST/v2.png" "$OUT"

  assert_fail "script fails on unreachable URL" \
    env CURL_RETRIES=0 WRAPPED_CARD_URL="file://$TMPDIR_TEST/does-not-exist.png" OUTPUT_PATH="$OUT" "$SCRIPT"
  assert_ok "existing valid PNG is preserved after fetch failure" cmp -s "$TMPDIR_TEST/v2.png" "$OUT"
fi

echo ""
echo "Summary: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
