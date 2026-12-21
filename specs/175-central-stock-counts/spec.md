# Central stock counts

Issue [#24](https://github.com/riqobth/bthwani/issues/24)

Merchants can record a physical count of unlocated stock, including held reservations and excluding stock transferred to branches. The available balance becomes the physical count less the current held quantity. Counts below held quantity are rejected.

The owning inventory function serializes against stock movements, checks the expected movement and current Store ownership, and retains an immutable request receipt. Repeating the same request returns its receipt. Changed requests and stale movements conflict. Shared offers receive updated revisions when availability changes.

Merchant reviews the count before submitting. An uncertain result retains the request locally for recovery after reload. Branch counts, receiving and lot tracking remain separate work.
