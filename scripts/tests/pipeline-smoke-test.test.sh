#!/usr/bin/env bash
set -euo pipefail

smoke_test="$(cd "$(dirname "$0")/.." && pwd)/pipeline-smoke-test.sh"
fixture=$(mktemp -d)
trap 'rm -rf "$fixture"' EXIT

cat > "$fixture/curl" <<'CURL'
#!/usr/bin/env bash
set -euo pipefail
headers=""
output=""
url=""
while (($#)); do
  case "$1" in
    --dump-header) headers="$2"; shift 2 ;;
    --output) output="$2"; shift 2 ;;
    --write-out|--max-time|--max-redirs|--header) shift 2 ;;
    --silent|--show-error|--compressed|--location) shift ;;
    http://*|https://*) url="$1"; shift ;;
    *) echo "Unexpected curl argument: $1" >&2; exit 2 ;;
  esac
done

case "$url" in
  http://fixture.test/)
    location="https://fixture.test/"
    [[ "$CASE" == redirect-location ]] && location="https://wrong.test/"
    printf 'HTTP/1.1 301 Moved Permanently\r\nLocation: %s\r\n\r\n' "$location" > "$headers"
    if [[ "$CASE" == redirect-status ]]; then printf 302; else printf 301; fi
    ;;
  https://fixture.test/health)
    if [[ "$CASE" == transport ]]; then echo "Connection failed" >&2; exit 7; fi
    case "$CASE" in
      health-down) printf '{"status":"DOWN"}' > "$output" ;;
      health-json) printf 'not JSON' > "$output" ;;
      *) printf '{"status":"UP"}' > "$output" ;;
    esac
    if [[ "$CASE" == health-http ]]; then printf 503; else printf 200; fi
    ;;
  https://fixture.test/)
    if [[ "$CASE" == root-status ]]; then printf 503; else printf 200; fi
    ;;
  *) echo "Unexpected URL: $url" >&2; exit 2 ;;
esac
CURL
chmod +x "$fixture/curl"

run_case() {
  local scenario="$1" expected_status="$2" expected_failures="$3" actual_status
  if CASE="$scenario" PATH="$fixture:$PATH" APP_NAME=fixture TEST_URL=fixture.test \
    JUNIT_OUTPUT_PATH="$fixture/results.xml" bash "$smoke_test" > "$fixture/output" 2>&1; then
    actual_status=0
  else
    actual_status=$?
  fi
  if [[ "$actual_status" != "$expected_status" ]] ||
    ! grep -Fq "<testsuite name=\"Pipeline smoke tests\" tests=\"3\" failures=\"$expected_failures\">" "$fixture/results.xml"; then
    echo "Unexpected result for $scenario (exit $actual_status)" >&2
    cat "$fixture/output" >&2
    exit 1
  fi
}

run_case pass 0 0
for scenario in redirect-status redirect-location health-http health-down health-json root-status transport; do
  run_case "$scenario" 1 1
done
echo "Pipeline smoke test regression checks passed"
