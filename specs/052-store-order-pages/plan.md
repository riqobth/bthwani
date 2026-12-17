# Plan

Use the existing Store/order index to pick a bounded set before projecting
lines and returns. Keep the previous list contract and one canonical order
mapper. Reuse the OrderPage envelope and product controls. Board navigation
reads only the requested order page, and a lost command reply causes a
scoped read rather than another write.
