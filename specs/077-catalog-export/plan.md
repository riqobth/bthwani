# Plan

Reuse the authorized catalogue read, CSV parser and existing platform download and sharing adapters. Extend the import format with an optional availability column while preserving the original five-column format. Export in chunks of at most 80 rows.

[OWASP CSV Injection](https://community.owasp.org/attacks/CSV_Injection) documents spreadsheet interpretation and limitations of escaping. Reject risky text prefixes instead of modifying titles or relying on a universal spreadsheet escape. This does not certify every spreadsheet program.

Android physical-device verification opened the system share sheet with the generated CSV filename and one item. No external recipient was selected. iOS sharing remains unverified.
