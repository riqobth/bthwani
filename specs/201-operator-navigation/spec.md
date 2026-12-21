# Operator workspace navigation

Operators can open existing workspaces from a compact Arabic sidebar. Domain groups expand on demand and the active section remains visible after direct navigation. Operators can pin sections in the current browser and remove them. Search matches section names, pending store submissions and marketing campaigns the current Operator is authorized to read. Selecting a result opens its owning workspace with the matching record selected or filtered. A failed read must not appear as an empty result.

## Acceptance
- Existing URLs and permission checks remain in force.
- Pinned section IDs contain no account or record data and storage failure does not block navigation.
- Search normalizes Arabic spelling and digits, clears stale results and does not request campaign data before authentication.
- Campaign results open the matching campaign in the existing workspace. Store results open the existing review queue.
- Loading, empty, denied and failed reads remain distinguishable. The coupon table is hidden when loading fails.
- Keyboard, compact drawer and desktop navigation work with the existing Ant Design components.

## Marketing overview

Provide a direct entry to active and scheduled campaigns, featured counts and seven-day coupon-linked completed-order results. Link to the existing campaign and results workspaces. Separate partial read failures from empty results and preserve currency per result. The overview does not establish causal attribution or change merchant consent.

## Alternatives and limits

The flat menu exposes every section at once and makes the sidebar long. Grouped Ant Design menus preserve existing routes and support compact screens. A new server search could bound response size and search additional records, but requires a separate owner-backed query and contract. The current search reuses the existing authorized campaign list once per search session and pending store submissions. The list is currently unbounded. Introduce server-side filtering and pagination when measured payload or latency makes this approach unsuitable. Search does not cover all stores or orders.

Browser preferences contain section IDs only and storage failures are ignored. Search responses are discarded after session changes or search closure. A 401 clears the session, a 403 denies the affected search source, and other failures offer retry. The existing server remains responsible for authorization.

## Profile and workspace entry

Use الرئيسية for the overview. A group with one destination opens directly. Keep store reviews with store management and interface banners with marketing. The header profile exposes the current account, appearance preference, security and logout. Appearance follows the device by default and can be set locally to light or dark. These preferences grant no access to workspace data.
