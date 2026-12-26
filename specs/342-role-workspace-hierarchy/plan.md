# Plan

Use the existing BTHWANI tokens, images, navigation and authorized reads.
Compose the universal Expo UI search control with the product theme and use
Expo Image for Customer photography. Keep Operator on Ant Design.

## Reference decision

Fleetbase Storefront `1b6c0b07a850e8253ec6609632b9af8165a0c3f5`,
`addon/templates/home.hbs` and `addon/controllers/home.js`, shows the active
Store and a permission-scoped action. Its `server/src/Http/Controllers/AnalyticsController.php`
at `574e06c441e97072e30fcb30eea55416fb140de1` identifies work awaiting
confirmation. Adapt the work-first principle to BTHWANI's existing authorized
summaries. Keep the existing role navigation and domain actions.

Delivery Plus Customer `4de75ed6b2b7f717fc182e13c7bb447c277ba312`,
`src/app/(app)/(tabs)/home.tsx`, places search and filters alongside the
customer discovery context. Its Driver and Restaurant home files at
`82d04411177cdbafe685124bb15bbbb1304dcafb` and
`719c262c5edf32f00e79b439157f612aa0ea7a75` organize around current work.
Adapt that hierarchy to BTHWANI's own store and mission contracts.

Enatega `d9eb29e8b32b6ec11ee038f94d43caa0eba54bab`,
`enatega-multivendor-admin/lib/ui/screen-components/protected/home/stats-table/index.tsx`,
provides a responsive metrics grid. Retain the existing Ant Design grid while
placing actionable work first. No reference code, assets or dependencies are
copied.

The previous Customer path placed promotional sections before search. The new
path opens search on Home and filters in place. Merchant previously required
finding the orders card below intake status. Captain previously placed metrics
and availability above current work. Operator previously displayed metrics
before the work table. Each role now uses its existing data and action handlers.

## Marketplace product results

Keep the public search state in the mounted Customer workspace. Reuse the
canonical Store link with the existing item parameter and Store-owned item
lookup. Only openings from the current search use its navigation history.
Direct links retain the marketplace fallback. Invalidate the search generation
on edits and keep the page offset on failure. This changes Customer navigation
and recovery without changing API inputs, publication rules, price, availability
or cart authority. The pinned reference comparison above still applies to the
search entry and layout. BTHWANI already provides the precise product route.
