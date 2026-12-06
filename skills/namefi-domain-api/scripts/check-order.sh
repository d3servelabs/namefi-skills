#!/usr/bin/env bash
# Usage: check-order.sh <orderId> [--poll]
# Checks the status of a Namefi order.
# Pass --poll to keep polling until a terminal status is reached or the wait
# budget runs out (NAMEFI_POLL_MAX_SECONDS, default 600).

set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
source "${SCRIPT_DIR}/lib.sh"

ORDER_ID="${1:?Usage: $0 <orderId> [--poll]}"
POLL="${2:-}"
MAX_SECONDS="${NAMEFI_POLL_MAX_SECONDS:-600}"
TERMINAL_STATUSES="SUCCEEDED FAILED CANCELLED PARTIALLY_COMPLETED"

namefi_require_key
namefi_require_int "NAMEFI_POLL_MAX_SECONDS" "$MAX_SECONDS" 5 86400
MAX_SECONDS="$NAMEFI_INT"

is_terminal() {
  local status="$1" s
  for s in $TERMINAL_STATUSES; do
    [[ "$s" == "$status" ]] && return 0
  done
  return 1
}

delay=5
elapsed=0

while true; do
  namefi_request GET "/orders/${ORDER_ID}"
  status=$(printf '%s' "$NAMEFI_BODY" | jq -r '.order.status // .status // "UNKNOWN"' 2>/dev/null || true)
  status="${status:-UNKNOWN}"
  printf 'Order %s: %s\n' "$ORDER_ID" "$status" >&2

  if [[ "$POLL" != "--poll" ]] || is_terminal "$status"; then
    namefi_print_body
    exit 0
  fi

  if (( elapsed + delay > MAX_SECONDS )); then
    namefi_print_body >&2
    namefi_die "order ${ORDER_ID} is still ${status} after ${elapsed}s of polling; raise NAMEFI_POLL_MAX_SECONDS to wait longer"
  fi

  sleep "$delay"
  elapsed=$((elapsed + delay))
  # Back off so a slow registration costs a handful of requests, not hundreds.
  delay=$((delay * 2))
  if (( delay > 30 )); then delay=30; fi
done
