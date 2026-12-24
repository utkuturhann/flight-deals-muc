# Flight Deals MUC

A source-compliant flight-deal discovery project starting from Munich Airport (MUC).

## Current scope

- One-way and round-trip discovery targets, up to 12 months ahead.
- Economy cabin, one adult by default.
- Candidate destination list is in `config/destinations.yml`.
- PostgreSQL persistence in Neon.
- Scheduled GitHub Actions workflow every 30 minutes (UTC schedule at minute 7 and 37).
- RSS parsing is implemented as a discovery-lead importer, not a live airfare search engine.

## Important limitations

**No flight-search provider is currently configured.** Public RSS feeds may contain editorial deal announcements, but they are not a complete or reliable source of live fares. A feed item is not treated as a verified ticket price.

Candidate RSS sources are disabled by default. Before enabling any source, review its current terms, robots/access rules, rate limits, and rights to store, transform, and republish its content. Only set `access_status='allowed'` and `is_enabled=TRUE` after that review. The scanner deliberately queries only sources with both flags.

Do not bypass logins, CAPTCHAs, paywalls, access controls, or technical restrictions. Publicly visible does not automatically mean unrestricted reuse is permitted.

Instagram auto-publishing is **not configured**. It may require an eligible professional account, Meta app permissions/review, and platform access. Do not store Instagram credentials in source code.

## Database setup

The Neon database schema is provisioned in `database/migrations/001_initial_schema.sql`. The migration is idempotent and adds the `source_items` table used for feed discovery.

Set the pooled Neon connection string as the `DATABASE_URL` GitHub Actions repository secret. Use the pooled connection string with SSL enabled. Never commit `.env` or credentials.

For local development:

```bash
python -m venv .venv
source .venv/bin/activate
pip install -e ".[dev]"
cp .env.example .env
# Set DATABASE_URL in your shell; do not commit .env
python -m pytest
python -m flight_deals.cli check
python -m flight_deals.cli scan
```

## GitHub Actions

The workflow is `.github/workflows/scan.yml`. It can also be started manually using the Actions tab.

Add this repository secret:

- `DATABASE_URL`: Neon pooled PostgreSQL connection string.

GitHub scheduled workflows are best-effort and can be delayed during periods of high load. A 30-minute cron setting is not a hard real-time guarantee.

## Deal qualification roadmap

A deal should only be published after a live fare is independently checked and comparable with a meaningful historical baseline for the same route, travel dates, trip type, passenger count, cabin, and baggage conditions. We should avoid labeling a fare "cheap" based on a single feed headline or a broad global average.

## Zero-budget goal

The project is designed to start on free tiers, but **zero cost is not guaranteed**. Free-tier quotas, provider terms, Instagram eligibility, and service policies can change. Monitor Neon and GitHub usage and do not enable paid resources.
