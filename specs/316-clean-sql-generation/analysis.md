# Consistency and acceptance

The clean command previously invoked sqlc directly on canonical migrations.
Live development already staged a compatibility view. Both now use
the same staging and generation functions. The source snapshot includes the
generator and its dependencies. Generated-output inventory and source hashes
remain checked by the existing qualification.

The clean runtime qualification includes PostgreSQL migration and recovery
checks. Record its result separately from the focused generator checks.
