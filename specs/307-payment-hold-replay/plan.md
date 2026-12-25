# Plan

Use a forward migration at the Finance hold function. Keep the existing
order lock, authorization and ledger ownership. Check terminal or released
evidence before returning a historical hold. Preserve immutable entries.
Verify the PostgreSQL release and retry cases in a disposable database.
