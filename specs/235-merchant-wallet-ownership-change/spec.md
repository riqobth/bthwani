# Synthetic Merchant wallet ownership changes

[Finance #23](https://github.com/riqobth/bthwani/issues/23) owns external
wallet bindings. The financial operating decision in
[the owner audit](../../docs/BTHWANI-PRODUCT-AUDIT.ar.md#قرارات-المالك-المعتمدة-بشأن-التشغيل-المالي)
requires a Merchant to request a change and authorized staff to contact the
Merchant, verify ownership, approve and record it.

An active Merchant account owner can request a different synthetic provider
wallet and recover the request and its outcome on another device. The wallet
belongs to the Merchant account across its Stores. A delegated Store employee
cannot change the owner's wallet. The request never changes the active binding
by itself. Only a currently authorized Finance reviewer with fresh provider
ownership proof and an attributable reason may approve it. The requester cannot
review their own request. Rejection leaves the current binding unchanged.

The provider proof binds the original request, provider, proposed wallet and
authenticated owner subject. Preserve immutable requests, decisions and binding
versions. A repeated request or decision returns the original result when
inputs match. Conflicting decisions and stale versions fail. Keep at most one
pending request per Merchant and provider. Historical transfers and any
previously captured payout destinations retain their original binding.

This increment requires an owner-provisioned, verified synthetic initial
Merchant binding. It does not establish real onboarding, activate real providers,
authorize a payout or change ledger balances. Merchant top-up and payout
execution, Captain ownership, production rights and provider contracts remain
separate work.
