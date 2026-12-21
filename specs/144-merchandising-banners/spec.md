# Spec 144 — Controlled Platform Merchandising Banners

**Owner:** Issue #58 (Deliver Store/platform content, media and ordinary promotions)
**Branch:** `codex/post87-receipt-integrity`

## Problem
Platform merchandising banners/announcements are not yet implemented (`content/` module is 0%). Customer Home displays only a static hero banner, and Operators have no controlled surface to draft, publish, reorder, or archive promotional banners.

## Scope & Architecture
Canonical owner: `backend/internal/modules/content/` (`content` PostgreSQL schema).

### Database (`00116_content_banners.sql`)
- Table `content.banners`:
  - `id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY`
  - `title` (1..120 chars, trimmed, no control chars)
  - `subtitle` (0..240 chars, trimmed, no control chars)
  - `cta_label` (0..48 chars, trimmed, no control chars)
  - `target_route`: strictly constrained whitelist (`none`, `browse`, `parcels`, `rides`, or `^store:[1-9][0-9]*$`) — no arbitrary external URLs or executable code
  - `tone`: `accent` | `highlight` | `success` | `info`
  - `status`: `draft` | `published` | `archived`
  - `sort_order`: `0..10000` (default `100`)
  - `revision`: optimistic lock integer `>= 1`
  - `created_at`, `updated_at`
- Partial index `banners_published_idx` on `(sort_order ASC, id DESC) WHERE status = 'published'`.
- All direct table/sequence privileges revoked from `PUBLIC` and `scope_runtime`.
- `SECURITY DEFINER` functions with `SET search_path = pg_catalog`:
  - `content.banner_json(content.banners)`
  - `content.list_published_banners()` (public, max 12 published rows)
  - `content.operator_list_banners()`
  - `content.operator_create_banner(...)` (`22023` -> 400)
  - `content.operator_update_banner(...)` (`FOR UPDATE`, missing -> `NULL`/404, revision mismatch -> `40001`/409, invalid -> `22023`/400)

### HTTP Contract (`openapi.json`)
- `GET /content/banners` (`ListPublishedBanners`, public `200`, `503`)
- `GET /operator/content/banners` (`ListOperatorBanners`, Operator-only `200`, `401`, `403`, `503`)
- `POST /operator/content/banners` (`CreateOperatorBanner`, Operator-only `201`, `400`, `401`, `403`, `503`)
- `PATCH /operator/content/banners/{id}` (`UpdateOperatorBanner`, Operator-only `200`, `400`, `401`, `403`, `404`, `409`, `503`)

### Clients & UI
- `@bthwani/api-client`: `contentOperations` (`publishedBanners`, `operatorBanners`, `createOperatorBanner`, `updateOperatorBanner`) with strict validation and receipt ID check.
- `apps/operator`: `BannersPanel.tsx` («لافتات الواجهة») under «المتاجر والمحتوى».
- `apps/customer`: `Market.tsx` loads `api.publishedBanners()` gracefully and `MarketplaceResults.tsx` renders published banners as elevated `Card` announcements with safe in-app CTA navigation.

## Acceptance Criteria
1. `tools/locked-migrate/verify.py` passes `v116` + lock/interrupt probes (`117`/`118`).
2. `go test ./internal/modules/content/... ./internal/transport/httpapi/...` and `PASS canonical OpenAPI validation`.
3. `pnpm run check:fast` passes.
4. Live Playwright E2E: Operator creates & publishes a banner -> Customer sees it live on Home -> Operator archives it -> Customer no longer sees it, 0 console/page errors.
