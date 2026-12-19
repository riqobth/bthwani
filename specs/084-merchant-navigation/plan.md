# Plan

Keep the existing responsive navigation and semantic theme roles. Render expanded secondary links on the surface with surface text. Indicate the active section in More and its expanded list. Close the list when a section is chosen or the layout becomes wide. Verify narrow and wide browser navigation and theme rendering.

Chrome verification at 430 and 1200 pixels passed. The initial check exposed missing web ARIA state, so the navigation now explicitly supplies pressed and expanded states. A narrow screenshot was inspected for surface readability and selection. Native screen-reader behavior remains unverified.

The Merchant header owns these panels and their originating controls. Adapt the [WAI disclosure navigation keyboard pattern](https://www.w3.org/WAI/ARIA/apg/patterns/disclosure/examples/disclosure-navigation/) for Escape and focus return, without adding menu-widget roles or another overlay framework. Use existing semantic touch-target tokens. Keep the native Modal and its existing back/close behavior.

Use the existing [safe-area provider](https://appandflow.github.io/react-native-safe-area-context/docs/api/safe-area-provider/) at the native Modal root. Apply its bottom and lateral insets to the sheet rather than adjusting button coordinates or padding for one device.
