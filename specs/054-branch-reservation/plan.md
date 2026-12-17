# Implementation

Keep one Commerce checkout body, with the existing pickup selection supplying
the explicit branch. Order lines retain both the catalogue basis and their
actual Stock identity. Existing lines retain the unlocated identity; future
releases and consumption follow the stored allocation. Lock catalogue Stock
before located Stock so transfer, checkout and finalization serialize.

The existing catalogue adds location stock only when requested, using the
existing public Store and branch gates. Its legacy response stays unlocated.
Use the existing Store route, cart and confirmation controls; do not introduce
a second checkout, stock writer, or payment flow.
