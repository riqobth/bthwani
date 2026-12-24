# Consistency analysis

The native compiler owns type checking and CLI emission. The legacy alias owns
only compiler API access for the workspace checker and two test fixtures.
Both versions are pinned; no runtime application imports the alias. The
existing application and workspace acceptance checks remain in force.
