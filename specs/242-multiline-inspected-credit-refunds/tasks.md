# Tasks

- [x] T1 Define allocation, reference decision, alternatives and risks.
- [x] T2 Verify failing multi-line SQL acceptance and implement Finance.
- [x] T3 Integrate role selection, confirmation and per-line readback.
- [x] T4 Verify migration, concurrent posting, HTTP and browser recovery.
- [x] T5 Record evidence and remaining scope in #23 and #52.

The SQL fixture covers both refund orders, zero Merchant share, invalid
other-line prices, insufficient funds and request conflicts. The focused
browser journey records two inspected lines and reads both as Customer and
Merchant. The locked migration suite also exercises concurrent lines.

- [x] T6 Share line context and validate the readback against the inspected item.
- [x] T7 Exercise independent Customer and Merchant failure and recovery for full,
  partial, multiple-line and coupon receipts.
- [x] T8 Show the recorded amount, sources and original references to Operator
  after a lost response and a subsequent read. Verify the entry stays the same
  and no second confirmation or write is offered.
- [x] T9 Select all four receipt variants for shared view and Operator changes.
  Include Postman for the variants with saved collections.
