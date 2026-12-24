# Plan

Pin TypeScript 7 at each application build owner. Pin TypeScript 6 at the
workspace root for Nx and the three consumers of its compiler API. Resolve
those API consumers explicitly from the root.

Nx 24.1.1 declares a TypeScript 5/6 peer. The native compiler does not expose
the old AST and transpile API. Keep strict peer resolution and run application
type checks through their package scripts.

Verify the lockfile, workspace checks, native test fixtures, client compilation
and application exports. Revert the dependency and consumer changes together
if qualification fails.
