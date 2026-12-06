#!/usr/bin/env bash
# Usage: dns-create.sh <zoneName> <type> <name> <rdata> [ttl]
# Creates a DNS record in a zone.
#
# Examples:
#   dns-create.sh example.com A @ 203.0.113.10 300
#   dns-create.sh example.com TXT @ "v=spf1 include:_spf.google.com ~all" 300
#   dns-create.sh example.com CAA @ '0 issue "letsencrypt.org"' 300
#   dns-create.sh example.com CNAME www example.com. 300

set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
source "${SCRIPT_DIR}/lib.sh"

ZONE="${1:?Usage: $0 <zoneName> <type> <name> <rdata> [ttl]}"
TYPE="${2:?Missing <type> (e.g. A, CNAME, TXT, MX)}"
NAME="${3:?Missing <name> (use @ for apex)}"
RDATA="${4:?Missing <rdata>}"
TTL="${5:-300}"

namefi_require_key
namefi_require_int "ttl" "$TTL" 30 86400

# jq builds the document, so quotes and backslashes in a TXT or CAA value
# survive intact instead of ending the JSON string early.
BODY=$(jq -n \
  --arg zone "$ZONE" \
  --arg type "$TYPE" \
  --arg name "$NAME" \
  --arg rdata "$RDATA" \
  --argjson ttl "$NAMEFI_INT" \
  '{
    zoneName: $zone,
    records: [{type: $type, name: $name, rdata: $rdata, ttl: $ttl}]
  }')

namefi_request POST "/dns/records/batch" "$BODY"
namefi_print_body
