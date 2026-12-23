# Account recovery

Issue #53. An existing account holder can request recovery through the identity
provider, prove control of the registered recovery address and set a new
password. A recovery request gives no product role, ownership or grant.
Unknown addresses receive the same user-facing acknowledgement. Invalid,
expired or reused challenges cannot change credentials. A successful reset
returns the user to sign-in. Existing person and resource associations remain
unchanged. Never store recovery secrets in product state or logs.

Verifying the code ends the account's other sessions immediately, even if
the user abandons the password change. Explain this before code verification.
The recovery session is ended after the password attempt.

The shared browser flow serves Customer, Merchant, Captain and Operator.
Native recovery may use a trusted browser handoff followed by native sign-in
when the provider cannot safely issue a native session through recovery.
Production delivery, retention and privileged authentication require separate
qualification and owner decisions.
