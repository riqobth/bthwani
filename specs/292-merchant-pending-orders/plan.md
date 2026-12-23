# Plan

Extend the existing Store order page with a pending state. Reuse the order
owner's authorization and cursor and the existing Merchant order board.
Validate the state in the shared client and link the overview count to it.
Fleet-Ops at `a672cd15f38199ae8f32e392a54e08c24999613f` exposes order
status in `server/src/Models/Order.php` and handles order lifecycle in
`server/src/Http/Controllers/Api/v1/OrderController.php`. Adapt the status
filtering idea using BTHWANI's existing scoped order page. No upstream code
or dependencies are imported. Reuse existing semantic buttons and responsive
rows with Arabic labels. Recover an unconfirmed transition by reading the
original order, since it can leave the pending page.
