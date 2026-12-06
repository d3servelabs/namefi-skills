#!/usr/bin/env bash
# Usage: dns-update.sh <recordId> <zoneName> <type> <name> <rdata> [ttl]
# Updates an existing DNS record by ID.
# Get record IDs first with dns-get.sh.
#
# Example:
#   dns-update.sh abc123 example.com TXT @ "new-spf-value" 60

set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
source "${SCRIPT_DIR}/lib.sh"

RECORD_ID="${1:?Usage: $0 <recordId> <zoneName> <type> <name> <rdata> [ttl]}"
ZONE="${2:?Missing <zoneName>}"
TYPE="${3:?Missing <type>}"
NAME="${4:?Missing <name>}"
RDATA="${5:?Missing <rdata>}"
TTL="${6:-300}"

namefi_require_key
namefi_require_int "ttl" "$TTL" 30 86400

# Update is PUT /v-next/dns/record (singular) with the record id in the body -
# there is no /dns/records/{id} path on the API.
BODY=$(jq -n \
  --arg zone "$ZONE" \
  --arg id "$RECORD_ID" \
  --arg type "$TYPE" \
  --arg name "$NAME" \
  --arg rdata "$RDATA" \
  --argjson ttl "$NAMEFI_INT" \
  '{
    zoneName: $zone,
    id: $id,
    type: $type,
    name: $name,
    rdata: $rdata,
    ttl: $ttl
  }')

namefi_request PUT "/dns/record" "$BODY"
namefi_print_body
