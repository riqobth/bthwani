# Consistency analysis

TypeScript 7 owns application type checking and CLI emission. The root
TypeScript 6 dependency supplies the compiler API to the workspace checker
and two native test fixtures. Nx 24.1.1 supports TypeScript 6 as its peer.
Both versions are pinned and no runtime application imports the root API.
The existing application and workspace acceptance checks remain in force.

Nx recommends keeping the API and native compiler available together:
https://nx.dev/docs/kb/typescript-7
