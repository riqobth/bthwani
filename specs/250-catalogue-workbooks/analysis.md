# Verification and decisions

Excelize v2.11.1 supplies XLSX decoding. Its BSD-3-Clause license and the
licenses of added runtime modules are recorded in THIRD_PARTY_NOTICES.md.
The Go module checksum verification passed. A whole-backend govulncheck
v1.11.0 source scan reported no vulnerabilities after updating the affected
Go modules. This result is limited to the scanner database and build scope.

The Store owner is checked before reading the request body. Preview is
read-only and does not persist the workbook. Archive expansion, entry count,
worksheet coordinates and returned cell sizes are bounded. Unsupported
content is rejected. Raw numeric values prevent formatting from rounding
prices before review. Barcodes should be text to preserve leading zeros.

Independent local review identified parser boundary and numeric formatting
risks. Regression tests cover those cases, invalid shared-string references,
hidden sheets, formulas, external relationships, oversized coordinates and
authorization before body read. Existing catalogue jobs own all writes.

The focused Chrome journey selected a sheet from a synthetic XLSX workbook,
reviewed an existing offer and checked the durable result. Web builds,
live/fast checks, Go tests and module verification passed. The focused
qualification also exercises the existing import recovery and update paths.
Postman evidence is recorded in the owning issue after the final run.

Native device interaction remains unverified. The connected Android device
was locked. The Go race check could not run on this host because a C compiler
was unavailable. No iOS build or paid service was started.
