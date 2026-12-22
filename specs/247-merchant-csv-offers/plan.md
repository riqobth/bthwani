# Plan

Parse bounded CSV locally, map headings, review matches and persist approved
commands before sending any writes. Reuse the Store shared catalogue search
and idempotent offer endpoint. Keep recovery storage scoped by account, Store
and native service origins. Verify parsing, duplicate detection, interruption
and replay with focused tests and the affected Merchant browser journey.
