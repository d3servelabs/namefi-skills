---
name: namefi-domain-api
description: Interact with the Namefi API to check domain availability and price, register domains, manage DNS records, and check order status. Use when checking whether a domain is free, registering a domain, looking up DNS records, creating/updating/deleting DNS records, or checking the status of a Namefi order. Requires NAMEFI_API_KEY environment variable for everything except the availability check.
---

# Namefi Domain API

Manage domains and DNS via the Namefi REST API at `https://api.namefi.io/v-next`.

## Prerequisites

```bash
export NAMEFI_API_KEY=<your-api-key>         
export DOMAIN_NAME=example.com
```

Account must have NFSC balance before registering. See [Managing Your Balance](https://docs.namefi.io/docs/03-getting-started/02-your-balance).

The availability check in step 1 needs no API key and no balance.

## Workflow

### 1. Check availability and price first

```bash
bash scripts/check-availability.sh example.com
# Prints one line: the name, then "taken", "unsupported" (a TLD Namefi does
# not sell), or "available" and the yearly price
```

Registration spends real balance and is not reversible. Never register a name
the user has not seen as available, with its price.

### 2. Register a domain

```bash
bash scripts/register-domain.sh example.com
# Prints: {"id":"<orderId>", ...}
```

### 3. Poll order status until terminal

```bash
bash scripts/check-order.sh <orderId>
# Terminal statuses: SUCCEEDED | FAILED | CANCELLED | PARTIALLY_COMPLETED
```

### 4. Manage DNS records

| Action | Script | Key args |
|--------|--------|----------|
| List records | `scripts/dns-get.sh` | `<zoneName>` |
| Create records | `scripts/dns-create.sh` | `<zoneName> <type> <name> <rdata> [ttl]` |
| Update a record | `scripts/dns-update.sh` | `<recordId> <zoneName> <type> <name> <rdata> [ttl]` |
| Delete records | `scripts/dns-delete.sh` | `<zoneName> <recordId> [recordId...]` |

## Scripts

**check-availability.sh** — Check one or several domains (no API key needed)
```bash
bash scripts/check-availability.sh example.com
bash scripts/check-availability.sh example.com example.net example.org
```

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

- Check availability before registering: `check-availability.sh` with one name calls `/search/availability`; with several it calls `/search/bulk-availability` once.
- A TLD Namefi does not sell comes back with `supported: false` and no price; the script prints `unsupported` for it, not `taken`.
- A taken name's answer still carries a price. It is the standard registration price, not what the name would cost from its holder, so the script prints a price only for available names.
- Orders are **asynchronous** — always poll `check-order.sh` after registering.
- `durationInYears` defaults to `1` (max 10).
- DNS record `name` uses `@` for the zone apex.
- All scripts except `check-availability.sh` read `NAMEFI_API_KEY` from the environment and send it only to `api.namefi.io`. `check-availability.sh` sends no key.

## Additional resources

- [Register a Domain guide](https://docs.namefi.io/docs/03-getting-started/01-your-first-domain)
- [OpenAPI reference](https://api.namefi.io/v-next/openapi/doc)
