# Plan

Keep Kratos responsible for recovery challenges and password settings. Reuse
the existing authentication surfaces and client. Route only required provider
operations through the origin-checked gateway. Use a local synthetic delivery
sink in isolated development qualification. Verify successful recovery,
invalid and expired challenges, account isolation, session behavior and
sign-in with the new password. Do not expose delivery or secrets to product
logs.

Fleetbase Core API at e20c10711d906e6115be2867441371b4329c3a5a uses
src/Notifications/UserForgotPassword.php and
src/Http/Controllers/Internal/v1/AuthController.php for code-based reset.
IAM engine at caf12a1a14b8af83dce6d315a8d47a5150cee023 uses
addon/components/modals/change-user-password.js for administrative changes.
The former informs the challenge and delivery separation. The latter is not
a self-service ownership proof. Adapt the existing provider flow to preserve
identity authority. No Fleetbase code is imported.
[Shopify customer accounts](https://help.shopify.com/en/manual/customers/customer-accounts/upgrade/compare-features)
use passwordless email codes. That approach changes sign-in for every account,
so defer it here and retain the approved password sign-in journey. Kratos owns
the recovery challenge and credential update.

## Flow and boundaries

Use the provider's browser recovery flow with code verification. Initialize
GET /self-service/recovery/browser with JSON acceptance and same-origin cookies.
Submit POST /self-service/recovery?flow=<id> with the provider CSRF token,
method and email, then the code from the same flow. Parse only provider-issued
flow IDs and CSRF nodes. Use fixed same-origin endpoints, never arbitrary
provider action URLs. The successful challenge transitions to a provider
settings flow. Set the password only on that specific provider-issued flow
with its CSRF token and validated identity. Never initialize a generic
settings flow against an unrelated existing browser session.

A browser already signed in as another person must sign out before recovery.
Reject identity or flow changes across tabs. A recovery code is never written to
URLs, logs, persistent storage or product state. Clear it on exit or failure.
For an uncertain password submission, offer sign-in with the new password
without automatically replaying the write. Provider expiry and challenge
attempt limits remain authoritative. Verify unknown addresses receive the same
acknowledgement and assess provider response differences and rate controls.

Native recovery uses the trusted configured browser origin only if a supported
handoff exists. Never transfer a session token or recovery secret to the app
through a URL. Return to native sign-in after browser completion or cancellation.
If a trusted handoff cannot be established for a target, keep that target open.

Code recovery avoids links to the fixed provider public URL across role origins.
A separate product password database would duplicate credential authority.
The local sink accepts synthetic addresses only and has bounded memory and
retention. Production delivery and abuse controls require separate qualification.
