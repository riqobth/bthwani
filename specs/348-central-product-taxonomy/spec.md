# Central product taxonomy

## Decision

BTHWANI owns product categories. Merchants select existing categories and cannot
create store-specific categories. Product identity scope remains independent
of category ownership. Store categories are separately owned by the platform.
Independent services retain their own meanings.

## Acceptance

1. Operators manage a hierarchical category tree with names, aliases, icons,
   order and active state. Cycles and active children of inactive parents are
   rejected. Changes use revision checks and retain audit evidence.
2. New product proposals select an active platform category. Approved shared
   and Store-scoped products retain that category. New offers require an active
   category; existing order and inventory records remain readable.
3. Merchants browse the platform tree and can request a missing category for
   Operator review. They cannot write categories.
4. Customer discovery shows platform categories in configured order with icons.
   Product filters use category identities and include descendants.
5. Operators manage Store categories and assign them to Stores. Merchants select an
   active category when submitting a Store. Customer discovery displays a unified
   grid of Store categories and independent services.
6. Replace free-text category derivation and obsolete category controls where
   the new capability owns them. Verify Operator, Merchant and Customer journeys
   and unaffected Captain contracts.
7. Operators can search discovery categories, rename them without breaking
   assignments, preview and select icons, change visibility and reorder the
   complete registry atomically. Stale changes must be rejected. New categories
   receive an editable icon suggestion and an end-of-list position.

## Custom category icons

Operators can upload a transparent PNG, confirm usage rights, preview it and
select it for product or discovery categories. Uploaded icons can be reused
from the platform library. Built-in icons remain selectable. Category
identities and assignments remain unchanged when icons are replaced. Only
icons referenced by active categories are publicly readable. Invalid, oversized
or unauthorized uploads are rejected.
