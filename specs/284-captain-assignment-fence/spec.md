# Exclusive active Captain assignment

A Captain can hold at most one active delivery assignment across Stores and
platform deliveries. Claim checks availability and existing active work
atomically. A conflicting claim leaves the offer and any financial reservation
unchanged. Release or completion permits a later claim. Existing custody
obligations remain recoverable.
