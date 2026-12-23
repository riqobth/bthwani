# Customer order qualification evidence

Issue #52, product audit decision 47. Three distinct successful completed
orders with verified payment results qualify a Customer for ordinary repeat
ordering. Confirmation before qualification is proportionate to risk.
Unusual orders can require a reasoned review and appeal. Cancellations outside
the Customer's responsibility must not count against them.

This increment exposes a read-only, authenticated summary of verified evidence
to the Customer account. It does not make checkout decisions. Return a count
capped at three and indicate when evidence needs review. Never expose another
Customer's orders or financial details. Missing or conflicting evidence must
never create a negative customer score.

Verify wallet and cash settlement through the Finance owner's payment evidence.
Zero-payment orders need separate policy qualification. Do not infer settlement
from order status or customer fault from a complaint. Complete risk-based
confirmation and appeal remain open.
