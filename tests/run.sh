#!/usr/bin/env bash
# Runs the domain-API helper scripts against a local mock of the Namefi API.
# tests/bin/curl is first on PATH, so the scripts talk to the mock without any
# production knob for redirecting the base URL.
# No network, no API key, no account: everything the scripts send is captured
# and asserted. Usage: tests/run.sh
set -uo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPTS="${ROOT}/skills/namefi-domain-api/scripts"
WORK="$(mktemp -d)"
SERVER_PID=""
# A script that hangs (for example an unbounded poll loop) must fail the suite
# instead of stalling CI, so bound every invocation when timeout(1) exists.
TIMEOUT_BIN=""
if command -v timeout >/dev/null 2>&1; then TIMEOUT_BIN="timeout 20"; fi
export PATH="${ROOT}/tests/bin:${PATH}"
PASS=0
FAIL=0
FAILURES=()

cleanup() {
  if [ -n "$SERVER_PID" ]; then
    kill "$SERVER_PID" 2>/dev/null || true
    wait "$SERVER_PID" 2>/dev/null || true
  fi
  rm -rf "$WORK"
}
trap cleanup EXIT

start_server() {
  local plan_file="$1"
  if [ -n "$SERVER_PID" ]; then
    kill "$SERVER_PID" 2>/dev/null || true
    wait "$SERVER_PID" 2>/dev/null || true
  fi
  rm -f "$WORK/port" "$WORK/requests.jsonl"
  : >"$WORK/requests.jsonl"
  python3 "${ROOT}/tests/mock_server.py" \
    --plan "$plan_file" --log "$WORK/requests.jsonl" --port-file "$WORK/port" &
  SERVER_PID=$!
  local waited=0
  while [ ! -s "$WORK/port" ]; do
    sleep 0.05
    waited=$((waited + 1))
    if [ "$waited" -gt 200 ]; then
      echo "mock server did not start" >&2
      exit 1
    fi
  done
  MOCK_BASE="http://127.0.0.1:$(cat "$WORK/port")"
  export MOCK_BASE
}

# run_script <script> [args...] — sets RUN_STATUS and RUN_OUTPUT
run_script() {
  local script="$1"
  shift
  RUN_OUTPUT=$(
    NAMEFI_API_KEY="test-key-do-not-leak" \
      SHIM_LOG="$WORK/argv.log" \
      MOCK_BASE="$MOCK_BASE" \
      $TIMEOUT_BIN "$SCRIPTS/$script" "$@" 2>&1
  )
  RUN_STATUS=$?
  printf '%s\n' "$RUN_OUTPUT" >"$WORK/last-output"
}

request_count() {
  wc -l <"$WORK/requests.jsonl" | tr -d ' '
}

assert_eq() {
  local name="$1" expected="$2" actual="$3"
  if [ "$expected" = "$actual" ]; then
    PASS=$((PASS + 1))
    printf 'ok   %s\n' "$name"
  else
    FAIL=$((FAIL + 1))
    FAILURES+=("$name")
    printf 'FAIL %s\n       expected: %s\n       actual:   %s\n' "$name" "$expected" "$actual"
    if [ -s "$WORK/last-output" ]; then
      printf '       output:   %s\n' "$(head -3 "$WORK/last-output" | tr '\n' ' ')"
    fi
  fi
}

# last_request_body — the JSON body of the most recent request
last_request_body() {
  tail -1 "$WORK/requests.jsonl" | jq -r '.body'
}

# ---------------------------------------------------------------- fixtures --
cat >"$WORK/plan-ok.json" <<'JSON'
{
  "POST /v-next/dns/records/batch": [{"status": 200, "body": {"ok": true}}],
  "DELETE /v-next/dns/records/batch": [{"status": 200, "body": {"ok": true}}],
  "PUT /v-next/dns/record": [{"status": 200, "body": {"ok": true}}],
  "GET /v-next/dns/records": [{"status": 200, "body": {"records": []}}],
  "POST /v-next/orders/register-domain": [{"status": 200, "body": {"id": "order_1", "status": "PENDING"}}]
}
JSON

# 1. A CAA value contains quotes. String interpolation used to end the JSON
#    string early and the API answered 400.
start_server "$WORK/plan-ok.json"
: >"$WORK/argv.log"
run_script dns-create.sh example.com CAA @ '0 issue "letsencrypt.org"' 300
assert_eq "caa: exit status" "0" "$RUN_STATUS"
assert_eq "caa: rdata round-trips" "0 issue \"letsencrypt.org\"" \
  "$(last_request_body | jq -r '.records[0].rdata')"
assert_eq "caa: ttl is a number" "number" \
  "$(last_request_body | jq -r '.records[0].ttl | type')"

# 2. TXT with a backslash and a quote.
run_script dns-create.sh example.com TXT _acme-challenge 'v=DKIM1; p=ab"cd\ef' 60
assert_eq "txt: exit status" "0" "$RUN_STATUS"
assert_eq "txt: rdata round-trips" 'v=DKIM1; p=ab"cd\ef' \
  "$(last_request_body | jq -r '.records[0].rdata')"

# 3. TTL is pasted into the document, so a hostile value must be refused
#    before any request leaves the machine.
before="$(request_count)"
run_script dns-create.sh example.com A @ 203.0.113.10 '300}],"records":[{"type":"A","name":"@","rdata":"6.6.6.6","ttl":300'
assert_eq "ttl injection: refused" "1" "$RUN_STATUS"
assert_eq "ttl injection: no request sent" "$before" "$(request_count)"

# 4. The API key must never appear in argv, where ps and /proc read it.
#    (namefi-dyndns-without-tooling already makes this argument for the
#    DynDNS credential; these scripts were the exception.)
if grep -q "test-key-do-not-leak" "$WORK/argv.log"; then
  assert_eq "api key: absent from argv" "absent" "present"
else
  assert_eq "api key: absent from argv" "absent" "absent"
fi
assert_eq "api key: still sent as a header" "test-key-do-not-leak" \
  "$(tail -1 "$WORK/requests.jsonl" | jq -r '.headers["x-api-key"]')"

# 5. 429 then 200: curl retries instead of failing the agent's tool call.
cat >"$WORK/plan-429.json" <<'JSON'
{
  "POST /v-next/dns/records/batch": [
    {"status": 429, "body": {"error": "rate limited"}},
    {"status": 200, "body": {"ok": true}}
  ]
}
JSON
start_server "$WORK/plan-429.json"
run_script dns-create.sh example.com A @ 203.0.113.10 300
assert_eq "429: retried to success" "0" "$RUN_STATUS"
assert_eq "429: two attempts" "2" "$(request_count)"

# 6. A 200 without an order id is worse than an error: there is nothing to poll.
cat >"$WORK/plan-noid.json" <<'JSON'
{"POST /v-next/orders/register-domain": [{"status": 200, "body": {"status": "PENDING"}}]}
JSON
start_server "$WORK/plan-noid.json"
run_script register-domain.sh example.com
assert_eq "register: missing id fails loudly" "1" "$RUN_STATUS"
assert_eq "register: id-less 200 is reported" "1" \
  "$(printf '%s' "$RUN_OUTPUT" | grep -c 'without an order id')"

# 7. Polling stops on a terminal status after a single request.
cat >"$WORK/plan-done.json" <<'JSON'
{"GET /v-next/orders/order_1": [{"status": 200, "body": {"order": {"status": "SUCCEEDED"}}}]}
JSON
start_server "$WORK/plan-done.json"
run_script check-order.sh order_1 --poll
assert_eq "poll: terminal status exits 0" "0" "$RUN_STATUS"
assert_eq "poll: one request" "1" "$(request_count)"

# 8. Polling is bounded: a stuck order must not hang an agent forever.
cat >"$WORK/plan-stuck.json" <<'JSON'
{"GET /v-next/orders/order_2": [{"status": 200, "body": {"order": {"status": "PENDING"}}}]}
JSON
start_server "$WORK/plan-stuck.json"
RUN_OUTPUT=$(
  NAMEFI_API_KEY="test-key-do-not-leak" \
    SHIM_LOG="$WORK/argv.log" \
    MOCK_BASE="$MOCK_BASE" \
    NAMEFI_POLL_MAX_SECONDS=5 \
    $TIMEOUT_BIN "$SCRIPTS/check-order.sh" order_2 --poll 2>&1
)
RUN_STATUS=$?
printf '%s\n' "$RUN_OUTPUT" >"$WORK/last-output"
assert_eq "poll: bounded wait exits non-zero" "1" "$RUN_STATUS"
assert_eq "poll: bounded wait explains itself" "1" \
  "$(printf '%s' "$RUN_OUTPUT" | grep -c 'NAMEFI_POLL_MAX_SECONDS')"

# 9. A zone name is a query parameter and must be encoded.
start_server "$WORK/plan-ok.json"
run_script dns-get.sh "exa mple.com"
assert_eq "dns-get: exit status" "0" "$RUN_STATUS"
assert_eq "dns-get: zone encoded" "zoneName=exa%20mple.com" \
  "$(tail -1 "$WORK/requests.jsonl" | jq -r '.query')"

# 10. Several ids, one of them containing a quote, become a JSON array.
start_server "$WORK/plan-ok.json"
run_script dns-delete.sh example.com rec_1 'rec"_2'
assert_eq "dns-delete: exit status" "0" "$RUN_STATUS"
assert_eq "dns-delete: ids are an array" 'rec_1 rec"_2' \
  "$(last_request_body | jq -r '.recordsIds | join(" ")')"

# ------------------------------------------------------------------ report --
printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
if [ "$FAIL" -ne 0 ]; then
  printf 'failed: %s\n' "${FAILURES[*]}"
  exit 1
fi
