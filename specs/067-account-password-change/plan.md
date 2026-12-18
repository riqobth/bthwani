# Implementation Plan: Account password change

## Design

Kratos owns credentials and privileged-session checks. Native clients use the settings API with a session token. Browser clients use the browser settings flow with CSRF protection through the origin-restricted proxy. The product database stores no passwords.

## References

- [Ory native settings flow](https://www.ory.com/docs/reference/openapi/create-native-settings-flow)
- [Ory self-service](https://www.ory.com/docs/kratos/self-service)

## Dependency and consistency analysis

The shared API client serves all roles. The Expo panel and Operator Ant Design panel share provider behavior. Account security remains available before role admission. Graphify's scoped code graph contained 50 nodes and 50 edges. UI Pro Max's password guidance informed visibility controls and explicit recovery feedback.
