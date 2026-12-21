# Stock receiving

Issue [#24](https://github.com/riqobth/bthwani/issues/24)

A Merchant records a physical delivery into unlocated stock using a unique delivery-line reference. Receiving adds available units and preserves existing reservations. The inventory owner records an immutable receipt and a receiving movement under the stock lock.

Retrying the same request returns the original receipt. Reusing a delivery reference with a different request or changing the original intent is rejected. The Merchant can recover an uncertain response after reload.

This increment covers unlocated physical receiving. Purchase orders, branch receiving, lots, expiry, supplier accounting and financial posting remain open.
