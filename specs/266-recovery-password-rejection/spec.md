# Recovery password rejection

A person recovering an account can correct a rejected password in the same
verified recovery session. A confirmed rejection must not end the session.
Unknown write outcomes retain the existing logout and sign-in verification
path. Refresh the settings form after rejection and verify its identity before
allowing another attempt. An expired or changed identity requires a new flow.

## Acceptance

- A rejected password leaves the verified session available for correction.
- A corrected password succeeds and ends the recovery session.
- Uncertain outcomes still end the recovery session without automatic retry.
- All four web applications use the same behavior.
