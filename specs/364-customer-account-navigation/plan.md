# Plan

Adapt the account directory shown in the supplied Tawseel One screenshots.
Use BTHWANI's Arabic typography, color tokens, and existing destinations.
Keep location selection in the existing browsing-location picker. Financial
terms for a potential subscription remain a product decision. Any future
prototype should use synthetic prices and an explicit renewal choice.

Customer owns the account menu and the existing account, order, wallet,
address, and support routes. Operator can preview the same menu through the
embedded Customer app. Merchant and Captain retain their role-specific
settings and account permissions. No shared account contract changes.

Use the shared BTHWANI account heading and Expo UI buttons for the directory
rows. Use three inline Expo UI controls for device appearance, with separate storage keys
for each application. Keep domain-owned wallet and security controls in their
existing views. The Merchant opens a full-screen account directory and retains
its personal accent editor in the appearance view.

Verify read-only access and navigation using the live synthetic profile.
Run the isolated saved-address, account-security, and embedded-preview journeys.

All four Web builds passed. The live synthetic Customer reached the wallet,
addresses, and order history at a narrow viewport. Isolated saved-address,
embedded-preview, and account-security journeys passed, including Captain
arrival and Operator escalation, preview write isolation, and browser
reauthentication for all four roles. TypeScript, check:live and check:fast
passed. Native app rendering and manual screen readers were outside this run.

## Account browsing location

On the connected Android reference, the account menu shows the current city
and opens a city chooser. REA frame
`ev_6d28138112c2db972416576c9f3c4cdad35ed20613d3afc2fba4d2a5db812234`
records the chooser. The observed flow ended by closing it without selecting
a city. BTHWANI gives its existing location control room for the full label
on the account page. Selecting a city, service area, or saved address from
the account keeps that page open. Discovery still uses the chosen context.
The Operator's embedded Customer preview exercises the same transition
with a synthetic location.

The narrow Web preview passed at 390 px. The isolated saved-address journey
passed with the account route preserved and no address writes during the
location change. The four embedded previews passed their isolation checks.
All four Web builds, check:live and check:fast passed. Native app rendering
and manual assistive-technology checks remain open.

## Simplified account directory

The supplied Tawseel One account screenshots show navigation rows. The public
store listing confirms the customer app's scope. Keep BTHWANI's theme and
existing domain controls. Open security and wallet tools on demand and keep
the embedded preview navigation consistent. Use distinct React keys for
independent account panels.

## Account directories across roles

Use BTHWANI's existing colors, typography and permissions with the supplied
navigation hierarchy. Verify each role in the live Web preview and inspect
the native Android account and settings views. Verify appearance selection
and reopening, return navigation, and the absence of duplicate React keys.

The focused Web journeys passed for all three roles, including appearance
restoration after reload. Android inspection covered the three account menus,
Captain and Merchant security views, and the three appearance pickers.
TypeScript and the
affected live and branch checks passed. iOS and manual screen-reader checks
remain unverified.
