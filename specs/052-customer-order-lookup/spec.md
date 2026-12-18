# Find a Customer order by number

Owner: [Commerce #52](https://github.com/riqobth/bthwani/issues/52).

A Customer can open an owned order receipt by entering its number from order
history, including orders beyond the current page. Arabic and Persian digits
are accepted. Invalid or unsafe numbers cannot be submitted.

The existing receipt read authenticates the Customer and treats absent and
foreign orders identically. A failed read remains distinguishable from an
absent order. Searching never changes an order, payment or reservation.
Returning to history preserves the selected filter.

Opening and returning from a receipt preserves the selected history filter
and page boundary within the current session. Signing out clears both.
