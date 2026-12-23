# Consistency analysis

The catalogue owns category identities and product assignments. The Operator
manages global categories, and Store-authorized Merchant import reads active
suggestions without writing classification. Private products cannot receive a
global category. Customer discovery remains tracked in issue 58.

Category names and aliases share a unique normalized index. Creation receipts
preserve request identity and payload. Category changes record actor and
previous/current values. Assignment locks the category and product, checks the
product revision and advances linked offer revisions. An unchanged retired
assignment remains a no-op. Operator mutation locks the active role and
identity link before waiting for other locks.

Unknown creates retry the same request identity. Edits and assignments read
back current state before another revisioned write. Category retirement
preserves existing assignments. SQL fixtures cover ownership, replay, private
scope, retirement and audit. Concurrent checks cover retirement and Operator
suspension. Browser and HTTP contract checks cover the affected interfaces.

## Verification

The focused synthetic browser qualification passed 29 checks, including
lost-response creation replay, assignment readback and Merchant suggestions.
The saved Postman collection passed 10 cases and 24 assertions. Browser log
elapsed time was 108.6 seconds. Web builds passed for Customer, Merchant and
Operator. Android and iOS bundles exported successfully in 99.2 seconds.
Interactive native acceptance remains unverified because the device was
locked. Live and fast checks passed in 5.5 and 8.6 seconds respectively.
The client guard was verified with a failing mutation and a passing restoration.
Independent local review found and corrected migration immutability, Operator
revocation locking and retired-assignment recovery. External CodeRabbit review
was not used because private code disclosure was not authorized.

Full PostgreSQL migration qualification passed 502 checks in approximately
342 seconds, including concurrent retirement and Operator suspension.
