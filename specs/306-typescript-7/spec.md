# TypeScript 7 qualification

Use TypeScript 7.1.2 as the default compiler at the workspace root and for
application type checking and client compilation. Keep TypeScript 6.0.3
available only for Nx and existing compiler API consumers. No application
runtime or wire contract changes are intended.

Acceptance requires strict peer resolution, all four application type checks,
workspace ownership checks, affected native test fixtures, client compilation
and web exports. Expo's TypeScript recommendation is an explicit exception
until its SDK supports 7.1 or a new qualification establishes a replacement.
