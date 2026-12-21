# Plan

The catalogue owns immutable draft recipes and their component references. Inventory remains the owner of availability and reservations. Store owner authorization is checked under the existing ownership and grant locks. Store-scoped creation uses a request identifier and compares the normalized component list on replay. Readback is paginated and restricted to the owner.

The Merchant saves the current preview selection explicitly and can reopen saved recipes. An unknown outcome retains the request identifier and original selection for retry. A confirmed save does not imply publication. New recipes can be created to revise a draft until a versioned editing contract is defined.

Checkout must eventually snapshot the recipe and aggregate demand with ordinary offers before locking stock in stable order. Existing checkout already groups by stock identity. No checkout or financial writer changes are included in this increment.
