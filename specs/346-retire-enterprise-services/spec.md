# Retire generic enterprise services

The owner requested removal of the generic enterprise service workflow on
2026-12-26. This supersedes the enterprise portion of product decision 68
and the associated quote consent scope in decision 69. Logistics issue #57
and Communications issue #59 own the affected historical capabilities.

## Requirements

1. Customer and Operator applications expose no enterprise request, policy,
   quote, execution or correspondence workflow. Old Customer links cannot open
   the removed workspace.
2. Remove the HTTP routes, client operations and live handlers for the
   workflow. Revoke runtime access to its database functions.
3. Preserve historical requests, private documents, quotes and messages.
   Migration must stop if accepted or in-progress commitments remain for owner
   resolution. Do not automatically cancel or erase commitments.
4. Parcel requests, quotes, approval, tracking and delivery remain available.
5. Verify removed routes return 404, runtime privileges are revoked, retained
   data structures exist and parcel quote privileges remain available.
