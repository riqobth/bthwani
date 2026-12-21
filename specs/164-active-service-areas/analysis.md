# Analysis

Both creation functions previously accepted any positive area identifiers. The public geography catalog already owns active cities and service areas. Validate against it under shared row locks, preserving existing request receipts and preventing new unserviceable records.

## Verification

- PostgreSQL locked migration verification passed 278 checks, including inactive cities and areas, missing identifiers, same-area requests and exact parcel replay after retirement.
- Focused HTTP and Chrome qualification passed 51 checks. Rejected forms retain entered details and refresh available areas.
- `check:live` and `check:fast` passed. Tests used isolated synthetic data.
- Historical requests remain unchanged. Native device qualification remains open.
