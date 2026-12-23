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
- Any opaque six-digit HEX color can be selected. Renderers derive readable foregrounds and semantic colors, and clients reject malformed responses.
- Application drafts and publications optionally select Readex Pro, IBM Plex Sans Arabic or Cairo. Older values default to Readex Pro. Store and personal settings retain their existing scope.
- Web journeys exercise actual rendering and permission boundaries. Native behavior requires separate device evidence.

Customer and Captain Web follow the browser's light/dark preference, including a preference change while the existing workspace stays open. System changes do not replace published accents, selected pages, or sessions. This Web correction does not change the native appearance policy or Merchant's established Web sign-in behavior.

The Operator Appearance Editor enforces session and authorization boundaries (401/403) across application, global Store, and single Store targets. It exposes a shared accent field with a full color picker and optional HEX entry, visible RTL/LTR labels, unsaved-draft publish guidance, and resets restoration selections after restore or reload.

Canonical accent presets live in `@bthwani/design-tokens` (`appearanceAccentPresets`) and are shared by Operator and Merchant editors. Merchant Store appearance shows unsaved-draft submission guidance, and Merchant personal appearance surfaces HEX validation errors and disables inputs while saving.

Embedded application previews mount only a synthetic experience, never the authenticated workspace or its session and mutation handlers. In a real browser the Customer, Merchant, Captain, and Operator previews must permit their local simulated interactions with no login controls, no API writes, and no changes to genuine data. Normal non-embedded routes continue to mount the live workspace and preserve session restoration, account security and domain operations.

## Optional Store sections
Merchants and Operators may order the Store's campaign and bundle sections in the appearance draft. The overview, availability warnings, catalog and cart retain their responsibilities. Older appearances use campaigns before bundles. Only the two supported sections may occur, once each. Publication and restoration retain the existing authorization and revision rules and never change campaign, bundle, inventory or order records.
