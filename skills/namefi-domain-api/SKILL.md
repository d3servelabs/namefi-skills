---
name: namefi-domain-api
description: Interact with the Namefi API to register domains, manage DNS records, and check order status. Use when registering a domain, looking up DNS records, creating/updating/deleting DNS records, or checking the status of a Namefi order. Requires NAMEFI_API_KEY environment variable.
---

# Namefi Domain API

Manage domains and DNS via the Namefi REST API at `https://api.namefi.io/v-next`.

## Prerequisites

```bash
export NAMEFI_API_KEY=<your-api-key>         
export DOMAIN_NAME=example.com
```

Account must have NFSC balance before registering. See [Managing Your Balance](https://docs.namefi.io/docs/03-getting-started/02-your-balance).

## Workflow

### 1. Register a domain

```bash
bash scripts/register-domain.sh example.com
# Prints: {"id":"<orderId>", ...}
```

### 2. Poll order status until terminal

```bash
bash scripts/check-order.sh <orderId>
# Terminal statuses: SUCCEEDED | FAILED | CANCELLED | PARTIALLY_COMPLETED
```

### 3. Manage DNS records

| Action | Script | Key args |
|--------|--------|----------|
| List records | `scripts/dns-get.sh` | `<zoneName>` |
| Create records | `scripts/dns-create.sh` | `<zoneName> <type> <name> <rdata> [ttl]` |
| Update a record | `scripts/dns-update.sh` | `<recordId> <zoneName> <type> <name> <rdata> [ttl]` |
| Delete records | `scripts/dns-delete.sh` | `<zoneName> <recordId> [recordId...]` |

## Scripts

**register-domain.sh** — Register a domain (1 year, async)
```bash
bash scripts/register-domain.sh example.com
```

**check-order.sh** — Get current order status
```bash
bash scripts/check-order.sh <orderId>
```

**dns-get.sh** — List all DNS records for a zone
```bash
bash scripts/dns-get.sh example.com
```

**dns-create.sh** — Add one DNS record
```bash
bash scripts/dns-create.sh example.com TXT @ "v=spf1 include:_spf.google.com ~all" 300
```

**dns-update.sh** — Update an existing record by ID
```bash
bash scripts/dns-update.sh <recordId> example.com TXT @ "new-value" 60
```

**dns-delete.sh** — Delete one or more records by ID
```bash
bash scripts/dns-delete.sh example.com <recordId1> <recordId2>
```

## Notes

- Orders are **asynchronous** — always poll `check-order.sh` after registering.
- `durationInYears` defaults to `1` (max 10).
- `ttl` defaults to `300` and must be a whole number between `30` and `86400`.
- DNS record `name` uses `@` for the zone apex. `rdata` is passed to the API as
  given, so a quoted value works without extra escaping:
  `bash scripts/dns-create.sh example.com CAA @ '0 issue "letsencrypt.org"' 300`
- `check-order.sh --poll` stops at a terminal status or after
  `NAMEFI_POLL_MAX_SECONDS` (default `600`), whichever comes first.
- All scripts read `NAMEFI_API_KEY` from the environment and send it only to
  `api.namefi.io`. The key is passed to `curl` through a config on stdin, so it
  does not appear in `ps`, in `/proc/<pid>/cmdline`, or in shell history.
- On failure the scripts exit non-zero and print the response body, so the
  reason (401, 404, 429 after three retries) is visible instead of a bare
  `curl: (22)`.
- Requests time out after 10s to connect and 60s in total, and 429/5xx answers
  are retried three times.

## Additional resources

- [Register a Domain guide](https://docs.namefi.io/docs/03-getting-started/01-your-first-domain)
- [OpenAPI reference](https://api.namefi.io/v-next/openapi/doc)
