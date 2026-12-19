# Plan

Extend the existing batch checkpoint with optional skipped indices. Advance it before presenting the next row. Use the existing rejection classification and require a separate explicit action. Reuse existing Arabic controls and status feedback.

## Verification

The live Chrome journey exercised a lost response, exact replay, explicit rejection skip, reload, continuation and CSV download. The isolated `catalog-batch` browser qualification passed 9 checks and removed its test resources. Affected client tests, typechecking and runtime journey selection tests passed.
