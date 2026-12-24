# Plan

Pin the native compiler at each TypeScript build owner. Pin the legacy API as
an npm alias at the workspace tooling owner and resolve its three consumers
explicitly. The native compiler does not expose the old AST and transpile API.
Regenerate the pnpm lockfile and verify strict peer resolution. Revert the
dependency and consumer changes together if qualification fails.

Nx 24.1.1 declares a TypeScript 5/6 peer. Keep the native compiler at the
application build owners rather than overriding that peer. Root tooling resolves
the legacy API explicitly; run application type checks through their package
scripts. No compatibility wrapper or peer-dependency override is needed.
