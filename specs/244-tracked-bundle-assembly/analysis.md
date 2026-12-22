# Consistency review

The original assembly consumes only untracked quantities. Keep that behavior
for requests without an output code. The new mode requires fully tracked,
dated inputs and a new code unique within the output stock identity. Preserve
source lot quantities in the durable receipt and use the earliest expiry for
the output. Lot identity follows existing transfer and reservation functions.
Lock stocks before offers, aggregate shared inputs, and fence both modes in
the same request namespace. Reject incomplete evidence before committing.
An independent review identified these constraints and the need to preserve
legacy receipt shapes and request replay.

## Acceptance evidence

PostgreSQL qualification passed 481 checks in approximately 332 seconds,
including concurrent distinct requests and exact replay. The first full run
exposed a fixture identity collision, corrected before the successful run.
Chrome and HTTP qualification passed 35 checks, including lost-response
recovery and durable lot provenance. Postman passed four requests and 16
assertions. The affected live and fast checks and Merchant Web build passed.
Three targeted SQL mutations were detected. Native behavior remains unverified.
