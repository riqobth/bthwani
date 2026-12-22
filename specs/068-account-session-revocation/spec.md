# Feature Specification: End other account sessions

## User scenario

A signed-in person can end all other sessions while retaining the current session.

## Requirements

- FR-001 Delegate revocation to the identity provider using the current session.
- FR-002 Require explicit confirmation and allow cancellation.
- FR-003 Protect browser requests with an origin check.
- FR-004 Report uncertain outcomes without automatically repeating the command.
- FR-005 Bind the revocation to the product account previously verified by the
  client. The Identity owner validates the expected account and forwards the
  same captured credential to the provider. Reject mismatched or absent scope.

## Acceptance criteria

- AC-001 Other sessions become invalid while the current session remains valid.
- AC-002 Cancellation leaves other sessions valid.
- AC-003 Native and browser clients cannot revoke sessions of another identity.
