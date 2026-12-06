#!/usr/bin/env bash
# Usage: dns-get.sh <zoneName>
# Lists all DNS records for a zone.

set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
source "${SCRIPT_DIR}/lib.sh"

ZONE="${1:?Usage: $0 <zoneName>}"

namefi_require_key

NAMEFI_QUERY=$(jq -rn --arg zone "$ZONE" '$zone | @uri')

namefi_request GET "/dns/records?zoneName=${NAMEFI_QUERY}"
namefi_print_body
