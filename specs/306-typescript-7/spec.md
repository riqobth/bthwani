# TypeScript 7 qualification

Use TypeScript 7.1.2 for workspace type checking and client compilation. Preserve
the existing AST ownership checks and native test fixtures that depend on the
TypeScript 6 compiler API. No application runtime or wire contract changes.

Acceptance requires all four application type checks, workspace ownership
checks, affected native test fixtures, client compilation and web exports.
