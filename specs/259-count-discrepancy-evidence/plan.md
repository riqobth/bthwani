# Plan

Keep existing Inventory count functions as the sole stock writers. Add an
authorized command at their boundary that records approval evidence in the
same transaction, and revoke direct runtime access to the older writers.
Preserve replay of historical receipts. Extend Merchant review and recoverable
commands with the reason, and verify SQL, HTTP and affected browser journeys.
