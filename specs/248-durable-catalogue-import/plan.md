# Plan

Add a Store-scoped catalogue job and transactional step function in migration
223. Expose read, approve, advance and close through the catalogue HTTP owner.
Use the existing offer command and retain its original request identities.
Replace browser command persistence with server readback. Recover existing
local checkpoints before deleting them. Verify concurrent requests,
authorization, lost responses, close fencing, migration and browser recovery.
