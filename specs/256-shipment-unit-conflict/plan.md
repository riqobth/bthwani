# Plan

Reproduce the catalogue update error with an outstanding shipment. Extend
the existing catalogue update function in a forward migration to return
its established conflict result before writes. Retain the stock trigger.
Verify the HTTP conflict, Merchant recovery, concurrent dispatch and unit
change, and resolution followed by a successful edit.
