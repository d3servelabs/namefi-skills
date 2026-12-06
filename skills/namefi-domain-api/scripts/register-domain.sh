#!/usr/bin/env bash
# Usage: register-domain.sh <domain> [durationInYears]
# Registers a domain via Namefi API (async - poll check-order.sh for status).

set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
source "${SCRIPT_DIR}/lib.sh"

DOMAIN="${1:?Usage: $0 <domain> [durationInYears]}"
DURATION="${2:-1}"

namefi_require_key
namefi_require_int "durationInYears" "$DURATION" 1 10

BODY=$(jq -n --arg domain "$DOMAIN" --argjson duration "$NAMEFI_INT" \
  '{normalizedDomainName: $domain, durationInYears: $duration}')

namefi_request POST "/orders/register-domain" "$BODY"

ORDER_ID=$(printf '%s' "$NAMEFI_BODY" | jq -r '.id // empty' 2>/dev/null || true)
if [ -z "$ORDER_ID" ]; then
  # Without an order id the caller has nothing to poll, so an empty success is
  # worse than a loud failure.
  printf '%s: registration was accepted without an order id; response follows\n' "${0##*/}" >&2
  namefi_print_body >&2
  exit 1
fi

printf '%s\n' "$NAMEFI_BODY" | jq .
printf 'order: %s\n' "$ORDER_ID" >&2
