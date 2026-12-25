# Local development feedback

## Outcome

Developers can update the running product, check a completed change and prepare
it for integration with a short, repeatable local feedback loop.

## Acceptance

- Use native live refresh and a scoped save watcher for formatting, lint and
  type diagnostics.
- Reuse focused checks for changes and provide a read-only smoke check of selected
  running applications, the API, identity and database-backed public reads.
- Report stopped or unavailable services and invalid responses as failures.
  Never start, reset or modify the development environment as part of a check.
- Keep broader builds, required tests and security checks available at integration
  readiness, with independent CI and risk-based scope.
