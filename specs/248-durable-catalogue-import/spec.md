# Durable Merchant catalogue import

A Store owner can recover an approved CSV creation batch after closing the
browser or switching devices. The catalogue owns the immutable commands,
progress and explicit closure. One open job is allowed per Store. Each step
locks the job, executes the existing offer owner and records the result in the
same transaction. Retrying a step uses its expected index. Closing a partial
job requires the current index and fences delayed steps.

Only currently authorized Store owners may read or change jobs. Preserve
completed and abandoned evidence. Migrate any existing tab checkpoint using
its original offer request IDs before removing the local checkpoint.

Fleetbase Pallet 4b2cb8c38454ea156955d5088e1aa4f93500e744
server/src/Imports/ProductsImport.php supplies heading recognition only.
BTHWANI's existing catalogue command owns creation and duplicate checks.
