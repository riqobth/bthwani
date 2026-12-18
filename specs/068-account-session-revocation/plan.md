# Implementation Plan: End other sessions

## Design

Use the [Ory self-service session endpoint](https://www.ory.com/docs/reference/openapi/disable-my-other-sessions). The browser API permits only the DELETE route and requires an allowed Origin. Native clients supply their session token directly to Kratos.

## Dependency and consistency analysis

All roles use the same client operation. The existing account security panels present confirmation and recovery feedback. The scoped Graphify graph covers the client, proxy and shared panel. UI Pro Max guidance informed the confirmation and feedback states.
