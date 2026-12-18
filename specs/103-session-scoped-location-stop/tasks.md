# Tasks

- [x] Add scoped stop under the order lock with legacy compatibility.
- [x] Generate the HTTP and SQL bindings and update native callers.
- [x] Verify concurrent start and stop, malformed identifiers, replay and isolation.
- [x] Verify migration upgrade, local preview and Android export.

Evidence includes 31 focused runtime checks, 209 migration checks, client and Go tests, Android export and local preview migration. Older clients without a session identifier retain the legacy stop behavior.
