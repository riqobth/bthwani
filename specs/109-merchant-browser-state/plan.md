# Plan

Use the rendered submission status and verify the read-only values. Exercise preservation and explicit reversal of an unsaved method change before testing unrelated settings.

Keep staff reads scoped to the mounted Store and invalidate pending reads
when the view changes. Re-read after writes and require a successful read
before enabling further changes. Reuse the existing ownership authority.
