# Plan

Inventory owns the scoped read over shipment lot balances. Use the existing
Aden business date and the same bounded cursor contract as held order review.
Expose the read through the existing authenticated API and Merchant shipment
panel. Verify expiry after dispatch, partial resolution, authorization,
pagination and read failure against PostgreSQL and the browser.
