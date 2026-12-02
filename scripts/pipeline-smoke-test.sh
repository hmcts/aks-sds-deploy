#!/usr/bin/env bash
set -euo pipefail

: "${APP_NAME:?APP_NAME is required}"
: "${TEST_URL:?TEST_URL is required}"
: "${JUNIT_OUTPUT_PATH:?JUNIT_OUTPUT_PATH is required}"

tmp_dir=$(mktemp -d)
trap 'rm -rf "$tmp_dir"' EXIT
failures=0

check_redirect() {
  local status location
  if ! status=$(curl --silent --show-error --compressed --max-time 30 \
    --header 'Accept: application/json, text/plain, */*' \
    --dump-header "$tmp_dir/headers" --output /dev/null --write-out '%{http_code}' \
    "http://${TEST_URL}/"); then
    echo "HTTP redirect request failed" >&2
    return 1
  fi
  location=$(awk 'tolower($0) ~ /^location:/ { sub(/^[^:]*:[ \t]*/, ""); sub(/\r$/, ""); location = $0 } END { print location }' "$tmp_dir/headers")
  if [[ "$status" != 301 || "$location" != "https://${TEST_URL}/" ]]; then
    echo "Expected HTTP 301 redirect to https://${TEST_URL}/; got status $status and location $location" >&2
    return 1
  fi
}

check_health() {
  local status
  if ! status=$(curl --silent --show-error --compressed --location --max-redirs 21 --max-time 30 \
    --header 'Accept: application/json, text/plain, */*' \
    --output "$tmp_dir/health.json" --write-out '%{http_code}' \
    "https://${TEST_URL}/health"); then
    echo "HTTPS health request failed" >&2
    return 1
  fi
  if [[ ! "$status" =~ ^2[0-9][0-9]$ ]]; then
    echo "Expected a successful health response; got HTTP $status" >&2
    return 1
  fi
  if ! jq -e '.status == "UP"' "$tmp_dir/health.json" >/dev/null; then
    echo "Health response does not contain status UP" >&2
    return 1
  fi
}

check_root() {
  local status
  if ! status=$(curl --silent --show-error --compressed --location --max-redirs 21 --max-time 30 \
    --output /dev/null --write-out '%{http_code}' "https://${TEST_URL}/"); then
    echo "HTTPS root request failed" >&2
    return 1
  fi
  if [[ "$status" != 200 ]]; then
    echo "Expected HTTPS root HTTP 200; got $status" >&2
    return 1
  fi
}

run_check() {
  local name="$1" function="$2"
  if "$function"; then
    echo "PASS: $name"
    printf '  <testcase name="%s"/>\n' "$name" >> "$tmp_dir/cases.xml"
  else
    echo "FAIL: $name" >&2
    failures=$((failures + 1))
    printf '  <testcase name="%s"><failure message="Smoke test failed"/></testcase>\n' "$name" >> "$tmp_dir/cases.xml"
  fi
}

echo "Testing $APP_NAME at $TEST_URL"
run_check "HTTP redirect" check_redirect
run_check "HTTPS health" check_health
run_check "HTTPS root" check_root

{
  printf '<testsuite name="Pipeline smoke tests" tests="3" failures="%s">\n' "$failures"
  cat "$tmp_dir/cases.xml"
  printf '</testsuite>\n'
} > "$JUNIT_OUTPUT_PATH"

if (( failures > 0 )); then
  echo "$failures smoke test(s) failed" >&2
  exit 1
fi
