#!/usr/bin/env bash
# Usage: check-availability.sh <domain> [domain...]
# Says whether each domain is available and, if it is, what it costs per year;
# "taken" if someone holds it; "unsupported" if Namefi does not sell that TLD.
# Run it before register-domain.sh. Needs no API key: the search endpoints
# answer without one, and this script sends none.

set -euo pipefail

if [ "$#" -lt 1 ]; then
  echo "Usage: $0 <domain> [domain...]" >&2
  exit 1
fi

BASE_URL="https://api.namefi.io/v-next"

# One line per domain: name, then "unsupported", "taken", or "available" with
# the yearly price. An unsupported TLD comes back with no pricingDetails.
ROW='[.domain,
      (if .supported == false then "unsupported"
       elif .availability
       then "available",
            "\(.pricingDetails.registrationPrice.price.amount // "?") \(.pricingDetails.registrationPrice.price.currency // "")/year",
            (if .isPremium then "premium" else empty end)
       else "taken"
       end)] | @tsv'

if [ "$#" -eq 1 ]; then
  curl --fail --silent --show-error --get --globoff \
    --url "${BASE_URL}/search/availability" \
    --header "Accept: application/json" \
    --data-urlencode "domain=$1" | jq -r "${ROW}"
else
  QUERY=()
  for domain in "$@"; do
    QUERY+=(--data-urlencode "domains[]=${domain}")
  done
  curl --fail --silent --show-error --get --globoff \
    --url "${BASE_URL}/search/bulk-availability" \
    --header "Accept: application/json" \
    "${QUERY[@]}" | jq -r ".[] | ${ROW}"
fi
