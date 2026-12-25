# Plan — Operator developer administration

Owner: [#89](https://github.com/riqobth/bthwani/issues/89).

## Architecture

1. **PostgreSQL schema (`developer` schema, forward migration):**
   - `developer.api_credentials`: `id`, `key_prefix`, `secret_hash`, `scopes`,
     `owner_scope`, `state` (`active`/`rotated`/`revoked`), `expires_at`,
     `created_by`, `created_at`, `revoked_at`, `revision`.
   - `developer.webhook_endpoints`: `id`, `owner_scope`, `url`, `events`,
     `signing_secret_hash`, `state`, `revision`, `created_at`, `updated_at`.
   - `developer.webhook_deliveries`: `id`, `endpoint_id`, `event_id`,
     `event_type`, `attempt`, `status` (`pending`/`delivered`/`failed`/`unknown`),
     `http_status`, `diagnostic_code`, `next_retry_at`, `created_at`,
     `updated_at`.
   - Dedicated `scope_runtime` grants separated from ordinary Operator grants.
2. **Go owning module (`backend/internal/modules/developer/`):**
   - Secret generation/hashing, constant-time verification and scope matching.
   - Destination validator rejecting private/link-local/metadata ranges and
     redirects.
   - Signed delivery worker with HMAC-SHA256 (`X-Bthwani-Event-Id`,
     `X-Bthwani-Timestamp`, `X-Bthwani-Signature`) and bounded retries.
   - Redacted readback projections.
3. **HTTP contract (`backend/contracts/http/openapi.json` + generated client):**
   - `/operator/developer/credentials` (list, create, rotate, revoke).
   - `/operator/developer/webhooks` (list, create, update, disable, test-ping).
   - `/operator/developer/deliveries` (paginated redacted log, bounded retry).
4. **Operator UI (`apps/operator/src/features/developer/`):**
   - Reuse `useOperatorScopedAccess` and `OperatorWriteScope`.
   - One-time secret reveal modal with copy action and clear warning that the
     secret cannot be shown again.
   - Separate tabs for API credentials, webhook endpoints and delivery logs.
   - Arabic-first RTL layout following existing Ant Design Operator conventions.
5. **Verification:**
   - Go unit tests (crypto, scopes, SSRF validator, HMAC signing, redaction).
   - PostgreSQL migration/grant/concurrency tests.
   - Isolated synthetic HTTP consumer + Real Chrome Operator journey.
   - Postman collection verifying auth, rotation, revocation and denials.
