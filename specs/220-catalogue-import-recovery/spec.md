# Catalogue CSV import recovery

Issue [#24](https://github.com/riqobth/bthwani/issues/24).

Operator CSV identity import ignores blank lines (including CRLF exports) while keeping original CSV line numbers in validation errors, and pins the exact stopped row when creation/review fails so Operators can refresh and retry without repeating already-added rows.
