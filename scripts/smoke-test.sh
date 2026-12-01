#!/usr/bin/env bash
# A quick check that the store answers after a deploy.
#   ./scripts/smoke-test.sh http://<address-of-the-website>
set -euo pipefail

BASE="${1:?Usage: smoke-test.sh http://address-of-the-website}"
BASE="${BASE%/}"

check() {
  local name="$1" url="$2" expected="$3"
  local body
  body="$(curl -fsS --max-time 15 "$url")" || { echo "FAIL  $name ($url did not answer 2xx)"; exit 1; }
  if [ -n "$expected" ] && ! grep -q "$expected" <<< "$body"; then
    echo "FAIL  $name (the answer does not contain: $expected)"
    exit 1
  fi
  echo "OK    $name"
}

# retry for up to 2 minutes, the pods may need a moment after the deploy
for attempt in $(seq 1 12); do
  if curl -fsS --max-time 10 -o /dev/null "$BASE/"; then break; fi
  echo "waiting for the website... ($attempt/12)"
  sleep 10
done

check "website (index.html)"      "$BASE/"                    "<app-root>"
check "gateway + catalog"         "$BASE/api/categories"      '"success":true'
check "gateway + catalog (list)"  "$BASE/api/products"        '"success":true'
check "search service"            "$BASE/api/search?q=test"   '"success":true'
echo "Smoke test passed."
