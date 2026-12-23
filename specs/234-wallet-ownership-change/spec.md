# Synthetic Customer wallet ownership changes

[Finance #23](https://github.com/riqobth/bthwani/issues/23) owns approved
external wallet bindings. A Customer requests a new wallet reference. The
current binding remains effective until an authorized Finance reviewer
contacts the Customer, verifies ownership and approves the request.

The synthetic provider supplies an expiring ownership proof bound to the
request, provider, wallet and authenticated subject. Finance records the
reviewer, reason, proof reference and binding version. Rejection leaves the
current binding unchanged. Retries preserve the original request and decision.
Historical transfers retain their original owner and pending transfers retain
their captured binding. New transfers cannot use a retired binding.

The scope is synthetic Customer ownership. Merchant and Captain ownership,
real provider methods, permissions and production activation remain separate
owner decisions and work.
