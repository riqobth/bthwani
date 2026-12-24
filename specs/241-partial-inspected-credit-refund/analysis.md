# Response validation and historical qualification

The shared Finance HTTP validator checks the partial quantities and exact
role projection as well as the original order, item, request and evidence.
It rejects malformed receipts and unbalanced amounts before acknowledging
a financial write.

The pinned migration 216 and 217 upgrades passed 39 and 40 checks with
Chrome respectively. They preserve the original settled order and ledger
evidence across migration, then exercise current consent, refund, recovery
and role readback. The latest-schema three-journey batch passed 66 checks.
A fresh provider credit reference per isolated journey prevents collisions
when the synthetic provider survives database resets. No Postman run was
included in these focused checks.
