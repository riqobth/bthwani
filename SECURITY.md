# Security

Protect the code, data, identities, secrets, rights and boundaries in use now. Apply operational and production controls before the corresponding persistent, external or production use; do not make unrelated production readiness a prerequisite to isolated synthetic development. No stage distinction permits unsafe current behavior or disclosure. The repository is public; never expose private operational information, credentials, production data, vulnerability details or personal/financial/location data in commits, public issues, prompts, artifacts or logs.

## Reporting and response

Use [GitHub private vulnerability reporting](https://github.com/riqobth/bthwani/security/advisories/new) if enabled, or an owner-authorized private channel; verify availability and never report sensitive details publicly. Report suspected exposure promptly with minimum necessary evidence and affected scope. Assess severity, contain within authority, preserve protected evidence, identify affected credentials/data/consumers and root cause, coordinate authorized revocation/rotation or recovery, verify mitigation and regression, then close on evidence. Do not destroy evidence, rotate protected keys, disclose publicly or perform unapproved destructive actions. Keep temporary containment visibly incomplete until the cause is resolved.

## Security by design

Identify trust boundaries, abuse/failure cases, data flows, identities, ownership and least privilege before material sensitive design. Enforce current authentication, authorization, scoped grants, tenant/Store isolation and revocation at every protected owning operation; client hiding is not enforcement. Protect enrollment, recovery, refresh/session storage, cross-origin/device access and administrative operations. Validate untrusted inputs, external callbacks and media; constrain resource use, retries, abusive requests, uploads and tool calls at affected boundaries. Protect sensitive traffic and storage according to actual threats. Use defense in depth and negative tests, not assumed isolation from schema names or UI checks.

Policy management authority is distinct from permission to execute daily operations or manage a Store. Enforce both at the owning server operation, including current revocation and scope. A platform setting cannot bypass identity isolation, financial integrity, custody or privacy safeguards. Apply independent review or owner authorization to protected decisions where required. An Operator role alone does not grant it.

Private Merchant books are inaccessible through Operator and Store-staff
permissions. Enforce ownership for reads, writes, exports, search, notifications
and recovery. Protect synchronization caches and prevent book content from
entering logs or analytics. Service-managed encryption does not provide
end-to-end secrecy from the service. Follow the
[accounting decisions](docs/BTHWANI-BUSINESS-ACCOUNTING-DECISIONS.ar.md) for
the boundary and recovery requirements.

Define purpose, minimization, access, retention and authorized export/deletion of personal, financial and location information; preserve required historical and legal obligations. Owner approves applicable retention and disclosure policies. Separate synthetic development/test data and access from production; no real-data fixtures or shared production secrets. Local market provisioning must verify its owned disposable target and prevent real external effects. Follow [local synthetic data](docs/LOCAL-DEVELOPMENT-demo-DATA.md). Preserve exact money/data invariants, idempotency and reconciliation per [PRODUCT](docs/PRODUCT.md). No AI or model output can authorize money, identity, publication or security; minimize disclosed context, bound tools and cost, validate actions at owners, treat external content as untrusted and verify outcomes.

The [intelligence reference](https://github.com/bthwani3-netizen/samrim/blob/0fae2b0300eb9985a23e04b254f9110962b75fb9/docs/reference/intelligence-implementation-reference.md) provides candidate threat scenarios for assistants, media and paid calls. Apply the safeguards above to actual boundaries, including per-tool authorization, untrusted content, bounded consumption and safe handling of unknown outcomes. The reference grants no access to private data or external providers.

Minimizing user effort must preserve current authorization, tenant isolation, privacy and meaningful consent for consequential actions. Prefill only data the current actor may access for the task. Revalidate permissions and current facts at the owning operation, allow correction, and protect cached context on account switching. Do not silently execute financial, identity, custody or publication commitments from suggestions.

System observability requires a separately provisioned platform technical
read grant owned by Identity and checked on every diagnostic operation.
Store, business and Developer grants do not confer platform access. Audit
authorized diagnostic access without sensitive payloads. Keep collectors and raw telemetry on restricted
networks. Exclude secrets, request bodies, personal, financial and location
data from metrics, logs and traces. Do not expose raw SQL or identifiers that
can reveal private data in Operator views. Restrict any privileged diagnostic
access and audit it without recording sensitive payloads. Define retention,
sampling and export controls before collecting persistent or external data.
Verify denial, redaction and collection failure with synthetic data.

## Source, credentials and recovery

Use native secret scanning/push protection and least-privilege pinned workflow dependencies; verify their live state. Store secrets outside public Git and untrusted workloads, separate environment and migration/runtime privileges, restrict access and document authorized revocation/rotation/recovery. Qualify provenance, applicable direct/transitive rights, security and reproducible inputs for the actual use, with proportionate scans and review. A final outbound product license and comprehensive distribution audit are later gates unless needed for the current import, use or publication. Do not publish or adopt materials with unresolved applicable rights. Do not execute reference setup or dependency scripts blindly. Protect backup/configuration/key material, test isolated recovery and verify restored authorization, data and integrity. See [ARCHITECTURE](docs/ARCHITECTURE.md) and [DEVELOPMENT](docs/DEVELOPMENT.md) for ownership and acceptance. For sensitive changes verify the exact revision against affected trust boundaries and failure cases. Follow the [change acceptance policy](docs/DEVELOPMENT.md#work-and-acceptance). Apply the sensitive integration requirements specified at that canonical source. Automated findings and tests are evidence, not fabricated approvals. Operational separation of duties and protected owner decisions remain mandatory.

For conversation and assistant boundaries, apply per-resource authorization, revocation-safe writes, scoped private-state clearing and external-channel identity verification as specified in the [coordination specification](docs/COMMUNICATION-INTELLIGENCE-SPEC.ar.md). No model or channel grants business authority.
