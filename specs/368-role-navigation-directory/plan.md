# Plan

Reuse BTHWANI theme tokens and Expo UI menu rows and bottom sheet. The role
navigation owners define their own groups and selection handlers. The shared
sheet owns presentation and dismissal only. Customer destinations continue to
use existing routes and domain components. No API or persistence changes.

Verify narrow Web navigation, dismissal, role-specific selection, Customer
account return actions and order/cart navigation with synthetic sessions.
Check affected TypeScript and repository live and branch checks.

The invoice footer publishes only the existing validated action and total to
its containing sheet. Keep checkout decisions in CartReview. Use existing
location-filtered stores for campaign visibility. Preserve task and inventory
warnings while progressively revealing secondary role content.
