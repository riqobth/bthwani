# Account navigation consistency

The account directory follows the supplied visual hierarchy while retaining
BTHWANI's theme and existing domain controls. Customer location selection stays
in its existing picker. Merchant and Captain show only their own account actions.

The shared Expo UI row provides navigation and the inline appearance switch stores a
separate preference for each app. Security remains under the authenticated
session. The embedded Customer preview remains synthetic.

The focused Web journeys exercise all three account directories, return actions,
appearance selection and duplicate-key detection. Android inspection covered the
three account directories and settings views. iOS and manual screen-reader
verification remain open.

The Web checks also verify the accessible names of the three appearance buttons
and their selected state. At 320 px the row drops its decorative sun icon to
keep the controls within the viewport. Large text may wrap the row.

The supplied Tawseel One screens establish the directory hierarchy. The
[Fleetbase account templates](https://github.com/fleetbase/fleetbase/tree/bf22d4315b424a21f9eaea20916e96309162c832/console/app/templates/console/account)
at revision `bf22d4315b424a21f9eaea20916e96309162c832` place settings in
separate pages. The relevant paths are `console/app/templates/console/account.hbs`
and `console/app/templates/console/account/index.hbs`. BTHWANI retains that
separation and its existing role controls. The supplied mobile hierarchy and
qualified Expo UI controls fit the three mobile applications more closely than
Fleetbase's desktop window layout. No Fleetbase code or assets were imported.
