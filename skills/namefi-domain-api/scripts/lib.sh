# Shared plumbing for the Namefi REST helpers. Sourced, never executed.
# shellcheck shell=bash

NAMEFI_API_BASE="https://api.namefi.io/v-next"

NAMEFI_HTTP_STATUS=""
NAMEFI_BODY=""

namefi_die() {
  printf '%s: %s\n' "${0##*/}" "$*" >&2
  exit 1
}

namefi_require_key() {
  [ -n "${NAMEFI_API_KEY:-}" ] || namefi_die "NAMEFI_API_KEY must be set"
}

# namefi_require_int <name> <value> <min> <max>
# Rejects anything that is not a plain decimal integer in range and leaves the
# normalised value in NAMEFI_INT. Values are pasted into a JSON document, so a
# stray quote or comma must never get there.
NAMEFI_INT=""
namefi_require_int() {
  local name="$1" value="$2" min="$3" max="$4"
  [[ $value =~ ^[0-9]+$ ]] || namefi_die "$name must be a whole number, got: $value"
  NAMEFI_INT=$((10#$value))
  (( NAMEFI_INT >= min && NAMEFI_INT <= max )) ||
    namefi_die "$name must be between $min and $max, got: $value"
}

# namefi_request <method> <path> [json-body]
#
# Sets NAMEFI_BODY and NAMEFI_HTTP_STATUS. Exits non-zero with the response
# body on any non-2xx answer or transport error.
#
# The API key travels in a curl config on stdin (-K -), not in argv: arguments
# are world-readable via ps/procfs, which is the same reason
# namefi-dyndns-without-tooling keeps the DynDNS credential in a 0600 file.
namefi_request() {
  local method="$1" path="$2" body="${3-}"
  local -a args=(
    --silent --show-error --fail-with-body
    --connect-timeout 10 --max-time 60
    --retry 3 --retry-delay 1 --retry-max-time 45
    --request "$method"
    --url "${NAMEFI_API_BASE}${path}"
    --header "Content-Type: application/json"
    --header "Accept: application/json"
    --write-out '\n%{http_code}'
  )
  [ -n "$body" ] && args+=(--data-binary "$body")

  local raw rc=0
  raw=$(printf 'header = "x-api-key: %s"\n' "$NAMEFI_API_KEY" |
    curl -K - "${args[@]}") || rc=$?

  NAMEFI_HTTP_STATUS="${raw##*$'\n'}"
  NAMEFI_BODY="${raw%$'\n'*}"
  case "$NAMEFI_HTTP_STATUS" in
  [0-9][0-9][0-9]) ;;
  *) NAMEFI_HTTP_STATUS="000" ;;
  esac

  if [ "$rc" -ne 0 ]; then
    printf '%s: %s %s failed (curl exit %s, HTTP %s)\n' \
      "${0##*/}" "$method" "$path" "$rc" "$NAMEFI_HTTP_STATUS" >&2
    [ -n "$NAMEFI_BODY" ] && printf '%s\n' "$NAMEFI_BODY" >&2
    exit 1
  fi
}

# namefi_print_body — pretty-print the last response, falling back to raw text
# so a proxy error page is still visible instead of an empty screen.
namefi_print_body() {
  if [ -z "$NAMEFI_BODY" ]; then
    return 0
  fi
  if printf '%s' "$NAMEFI_BODY" | jq -e . >/dev/null 2>&1; then
    printf '%s' "$NAMEFI_BODY" | jq .
  else
    printf '%s\n' "$NAMEFI_BODY"
  fi
}
