# Consistency analysis

TypeScript 7.1.2 owns CLI type checking and client compilation. The root
`typescript-legacy` alias supplies the TypeScript 6 AST API to the workspace
checker and test fixtures. Nx 24.1.1 runs in its own workspace with TypeScript
6.0.3 as its peer. Strict peer resolution remains enabled.

Expo's online dependency check recommends ~6.0.3 for SDK 58.1.5. The scoped
TypeScript exception records this difference. Workspace tests verify the
qualified versions and reject additional excluded packages. Successful web
exports establish web build compatibility for this candidate. Native-only
behavior and release builds remain unqualified by these checks.

The new TypeScript API is available through `typescript/sync`. Existing AST
consumers require adaptation before they can move off the legacy alias.
