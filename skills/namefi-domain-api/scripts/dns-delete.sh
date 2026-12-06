#!/usr/bin/env bash
# Usage: dns-delete.sh <zoneName> <recordId> [recordId...]
# Deletes one or more DNS records by ID from a zone.
# Get record IDs first with dns-get.sh.

set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
source "${SCRIPT_DIR}/lib.sh"

ZONE="${1:?Usage: $0 <zoneName> <recordId> [recordId...]}"
shift

if [[ $# -eq 0 ]]; then
  namefi_die "at least one recordId is required"
fi

namefi_require_key

# jq turns the id list into a JSON array, so an id with a quote in it cannot
# break the document or append a record nobody asked to delete.
BODY=$(jq -n --arg zone "$ZONE" --args '
  {zoneName: $zone, recordsIds: $ARGS.positional}' -- "$@")

namefi_request DELETE "/dns/records/batch" "$BODY"
namefi_print_body
