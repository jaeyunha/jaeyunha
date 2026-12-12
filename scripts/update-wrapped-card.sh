#!/usr/bin/env bash
set -euo pipefail

WRAPPED_CARD_URL="${WRAPPED_CARD_URL:-https://git-wrapped.com/api/github/wrapped-card?username=jaeyunha&theme=0}"
OUTPUT_PATH="${OUTPUT_PATH:-assets/wrapped-card.png}"
MAX_TIME="${MAX_TIME:-60}"
CURL_RETRIES="${CURL_RETRIES:-3}"
CURL_RETRY_DELAY="${CURL_RETRY_DELAY:-5}"

mkdir -p "$(dirname "$OUTPUT_PATH")"
tmp_file="$(mktemp "${TMPDIR:-/tmp}/wrapped-card.XXXXXX.png")"
trap 'rm -f "$tmp_file"' EXIT

curl -fsSL \
  --retry "$CURL_RETRIES" \
  --retry-delay "$CURL_RETRY_DELAY" \
  --retry-all-errors \
  --max-time "$MAX_TIME" \
  -o "$tmp_file" \
  "$WRAPPED_CARD_URL"

if [ ! -s "$tmp_file" ]; then
  echo "Error: downloaded file is empty" >&2
  exit 1
fi

magic="$(od -An -tx1 -N8 "$tmp_file" | tr -d ' \n')"
if [ "$magic" != "89504e470d0a1a0a" ]; then
  echo "Error: downloaded file is not a valid PNG (header: $magic)" >&2
  exit 1
fi

if [ -f "$OUTPUT_PATH" ] && cmp -s "$tmp_file" "$OUTPUT_PATH"; then
  echo "Wrapped card unchanged."
  exit 0
fi

mv "$tmp_file" "$OUTPUT_PATH"
echo "Updated $OUTPUT_PATH."
