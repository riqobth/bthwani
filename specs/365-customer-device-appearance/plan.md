# Plan

Adapt the mode selection observed in the Tawseel Customer account. Keep
BTHWANI's theme provider and published font and accent. Own the preference
inside Customer, using browser storage on Web and SecureStore on native.
Use Account's existing settings navigation. The embedded Customer app
does not read or write the device preference.

The Tawseel Merchant and Captain apps showed sign-in entry screens.
Merchant showed a visible light/dark control and a password visibility
control before sign-in. Workspaces after sign-in could not be inspected.
BTHWANI Merchant reuses its workspace theme selection on the sign-in
screen. The controls bind to the existing sign-in drafts and keep account
and session contracts unchanged. Customer mode applies to the Customer app.

Verify Web reload, applied colors, account navigation, and all four role
previews. Run account security across roles to check sign-in, navigation,
session recovery and reauthentication. Record any native gap separately.

All four Web builds passed. Account security passed 26 checks, including
Customer mode after reload, Merchant sign-in controls and reauthentication in
all four apps. The four embedded previews passed their isolation journey.
A live 390 px Customer probe confirmed rendered color changes and that a
failed preference write preserves the previous mode. Check:live and check:fast
passed. Native appearance rendering and manual screen readers remain open.
