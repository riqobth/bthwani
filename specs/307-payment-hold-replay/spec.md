# Payment hold replay after release

Finance must reject a new payment hold request for a cancelled or rejected
order, even if the order has an immutable historical hold. A released or
settled hold cannot be reported as currently held. No additional postings
or stock changes may result. Active holds remain idempotent.

Owners: Finance #23 and Commerce #52.
