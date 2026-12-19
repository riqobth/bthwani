# Appearance publishing

## User journeys
- An Operator edits and publishes independent application defaults and can restore a prior publication.
- A Merchant may personalize the Merchant application while the published policy permits it.
- A Merchant submits a Store appearance for Operator review. An Operator can publish or restore it.
- An Operator can publish a global Store appearance. It supersedes earlier individual publications, and later individual publications take precedence.

## Acceptance
- Drafts do not change public rendering. Writes require current authorization and revision.
- Publication history remains attributable and immutable. Restoration creates a new publication.
- Personal settings remain account-scoped and never alter Store appearances.
- Colors meet the supported contrast threshold and invalid responses are rejected by clients.
- Web journeys exercise actual rendering and permission boundaries. Native behavior requires separate device evidence.

Customer and Captain Web follow the browser's light/dark preference, including a preference change while the existing workspace stays open. System changes do not replace published accents, selected pages, or sessions. This Web correction does not change the native appearance policy or Merchant's established Web sign-in behavior.

The Operator Appearance Editor enforces session and authorization boundaries (401/403) across application, global Store, and single Store targets. It exposes a shared contrast-checked accent field with curated accessible presets, visible RTL/LTR labels, unsaved-draft publish guidance, and resets restoration selections after restore or reload.

Canonical accessible accent presets live in `@bthwani/design-tokens` (`appearanceAccentPresets`) and are shared by Operator and Merchant editors. Merchant Store appearance shows unsaved-draft submission guidance, and Merchant personal appearance surfaces contrast validation errors and disables inputs while saving.
