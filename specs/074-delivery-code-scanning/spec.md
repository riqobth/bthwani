# Delivery code scanning

## Outcome
A Customer can scan the code displayed by the assigned Captain after delivery.
The existing manual entry remains available. Scanning fills the field and
never confirms receipt automatically.

## Acceptance
- Show a QR only when the Captain explicitly reveals the existing handoff code.
- Request camera permission only after the Customer chooses scanning.
- Accept only the existing handoff code format. Close the camera after a valid
  scan, on dismissal and when the app backgrounds.
- The Customer explicitly confirms receipt through the existing authorized
  delivery operation for the selected order and revision.
- Web retains manual entry. Permission denial and invalid codes allow recovery.
