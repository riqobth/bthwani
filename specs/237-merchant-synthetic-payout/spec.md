# Synthetic Merchant Cash Out

[Finance #23](https://github.com/riqobth/bthwani/issues/23) owns beneficiary
settlement and Cash Out. Owner decisions 62 and 63 require a shared payout
lifecycle, Finance approval, reservation and reconciliation of the original
provider reference.

An active Merchant owner can request an amount from settled available
funds for an approved synthetic wallet. The request reserves the amount and
captures the destination version. An authorized Finance reviewer can approve
or reject the request with a reason. Rejection releases the reservation.
Approval permits dispatch and reconciliation through the synthetic provider.
Confirmed success settles the reservation. Confirmed failure releases it.
An unknown or pending result keeps the amount reserved.

The original request and destination remain recoverable across retries and
wallet replacement. A staff member cannot approve their own request. The
provider receives the same reference and intent on retry. This increment
covers Merchants using synthetic providers only. Captain earnings and
Customer exceptional withdrawals require their own eligibility rules.
Real provider activation and actual money movement remain separate decisions.

An unconfirmed submission can be canceled by its original owner. Cancellation
records a durable tombstone under the same request lock, so a delayed submission
cannot reserve funds afterward. If submission already committed, return its
receipt instead. Browser tabs retain separate pending commands and recover each
original reference before accepting new work.
