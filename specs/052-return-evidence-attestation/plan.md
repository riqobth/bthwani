# Plan

Factor the current Finance evidence projection so the read and attestation use
the same snapshot. Hash its canonical JSON and the matched journal entry facts
in UTC; persist the immutable snapshot behind the Finance boundary. Serialize
the write on the original order, the same lock held by payment transitions.
No money, provider, stock, or order writer is called.
