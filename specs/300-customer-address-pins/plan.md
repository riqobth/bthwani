# Plan

Extend Geography's existing address authority and HTTP contract. Wrap the
existing authorized revisioned mutations so the pin and address commit
atomically. Clear stale pins on legacy address changes. Reuse the existing
coordinate parser and native picker.

The saved pin is not yet a Store order destination snapshot. Checkout
propagation and proximity verification remain separate acceptance work.
