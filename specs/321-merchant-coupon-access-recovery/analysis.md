# Consistency and risk analysis

The previous coupon list survived a failed refresh, and state and schedule
responses could update the view after its section changed. The Promotions owner
already checks current Store ownership and the active grant. The client now
requires a successful read for the current scope and fences late responses.
The Store workspace keys coupon management by Store.

A command can commit before its response is lost. An authorized list read
shows the current state; it cannot prove which actor made an identical
concurrent change. Recovery messages describe observed state and no automatic
retry occurs. Existing optimistic revisions and unique coupon codes remain the
server's conflict controls. If the grant is revoked, readback may be denied;
the client hides prior data and offers a refresh after access is restored.

Browser evidence uses the isolated Store-grant fixture to revoke and restore
the actual synthetic grant. It holds real responses after server processing
and checks that they cannot repopulate the view after navigation. The fixture
is test-only and exposes a random loopback capability for the seeded grant.

An in-memory notification tells a reopened same-session Store view to read
again when a command finishes after its original view unmounts. It carries no
coupon data and the receiving view rechecks authorization. A pending newer
command defers the refresh until its own readback completes.

The Merchant TypeScript check, scoped Biome lint, browser-script syntax check
and `git diff --check` passed. Biome reported style warnings and informational
diagnostics. The focused browser journey and final Web export remain pending
the shared generated-client freeze and integrated run.
