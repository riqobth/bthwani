# Ledger entry reconciliation

Issue [#23](https://github.com/riqobth/bthwani/issues/23)

An active Operator can inspect the posting balance of a journal entry from the ledger. Finance compares negative and positive postings in the entry currency using exact arithmetic. Missing postings and currency mismatches are reported separately.

This read does not change accounts, postings or financial terms. A balanced result establishes posting balance only. It does not certify external payment, beneficiary entitlement or provider settlement.
