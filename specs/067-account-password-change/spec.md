# Feature Specification: Account password change

## User scenarios

Authenticated Customers, Merchants, Captains and Operators can change their own password and sign in again with it.

## Requirements

- FR-001 Use the identity provider's settings flow for the current session.
- FR-002 Require matching password confirmation and clear both fields after submission.
- FR-003 Protect browser submissions with the provider CSRF token and the API origin guard.
- FR-004 Explain reauthentication and uncertain outcomes without automatically replaying a password.
- FR-005 Keep password values out of product storage and logs.

## Acceptance criteria

- AC-001 Native and browser flows authenticate with the new password and reject the old password.
- AC-002 Each role can reach account security, including a Captain awaiting admission.
- AC-003 Failed or uncertain changes clear the fields and provide a recovery path.
- Mismatched password confirmation displays an inline error (`كلمتا المرور غير متطابقتين.`) while keeping submission disabled.
