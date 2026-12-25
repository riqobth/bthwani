# Android read-only journeys

Verify Customer catalogue, price display and cart navigation, Merchant catalogue and Captain mission history on a connected Android development client using the synthetic local preview. Navigation must preserve product data and permissions.

Merchant smoke opens Account, reads the authorized security entry and closes by touch before entering the catalogue. Captain smoke returns from history using the explicit return-to-mission control rather than a separate tab. Neither route makes business writes.

Customer smoke also opens the cart from the shared navigation, reads its heading and returns to the home screen. It does not add or remove cart items or submit an order.
