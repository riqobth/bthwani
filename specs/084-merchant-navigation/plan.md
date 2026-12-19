# Plan

Keep the existing responsive navigation and semantic theme roles. Render expanded secondary links on the surface with surface text. Indicate the active section in More and its expanded list. Close the list when a section is chosen or the layout becomes wide. Verify narrow and wide browser navigation and theme rendering.

Chrome verification at 430 and 1200 pixels passed. The initial check exposed missing web ARIA state, so the navigation now explicitly supplies pressed and expanded states. A narrow screenshot was inspected for surface readability and selection. Native screen-reader behavior remains unverified.
