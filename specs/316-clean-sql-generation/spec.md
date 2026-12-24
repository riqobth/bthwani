# Clean SQL generation

The clean product qualification and live development generate bindings from
the same isolated sqlc schema view. The canonical PostgreSQL migrations remain
unchanged, including on generator failure. All domain query files and generated
outputs are included, and generated bindings must match the source snapshot.
