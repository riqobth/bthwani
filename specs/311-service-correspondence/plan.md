# Implementation plan

## Storage and authorization

Add migration 276 with a request-scoped message table, an exclusive
descending ID index and read/send functions. Resolve the current Customer
identity or active Operator before locking the request. Serialize new sends
and replay against the same request row. Deny direct runtime table access.
Use the existing Logistics text validator and request state authority.
Register the migration checksum and SQL fixture in the locked verifier.

## Contracts

Add the three correspondence schemas and four operations to
`backend/contracts/http/openapi.json`. Generate Go and TypeScript contracts
with the pinned tools. Put the collection under
`/{id}/correspondence/messages` to avoid the existing Go ServeMux
`/by-request/{requestId}` route intersection. Implement the Go adapter in
`backend/internal/modules/logistics/services/` and the client operations in
`packages/api-client/src/operations/service-correspondence.ts`. Validate
request scope, role, text, ordering and exact send receipts.

## Applications

Integrate private correspondence into the existing Customer and Operator
request details. Keep pending commands within the verified session and request.
Revalidate access on refresh and discard delayed results when scope changes.
Register focused tests and journey selection. Exercise both real application
surfaces with interrupted sends, denied reads, closure and account changes.

## Verification

Run the full locked migration verifier and the affected Go, client and
application checks. Extend the enterprise-services HTTP, Postman and browser
qualification to exercise correspondence. Check live, fast and staged lint,
and record measured evidence with the owning issues. Use a scoped 100x
correctness check for authorization and replay. Review the specification
against the implementation and record findings in analysis.
