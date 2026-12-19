# Feature Specification: Manage individual sessions

## User scenario

A signed-in person reviews active sessions and ends a selected session while retaining the current one.

## Requirements

- FR-001 Read only the current identity's sessions through the provider.
- FR-002 Show authentication and expiry times without exposing tokens or network addresses.
- FR-003 Require confirmation before revoking a selected session.
- FR-004 Support bounded pagination, refresh and uncertain outcomes.
- FR-005 Reject invalid session identifiers and protect browser writes with the origin guard.

## Acceptance criteria

- AC-001 Revoking one session leaves current, other and foreign sessions valid.
- AC-002 Cancellation has no effect.
- AC-003 Browser and native clients can read and revoke authorized sessions.
- Ending all other sessions refreshes any open session list automatically so revoked sessions are no longer shown.
