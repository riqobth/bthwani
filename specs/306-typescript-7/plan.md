# Plan

Pin TypeScript 7.1.2 at the root and each application and Expo UI build owner.
Install the TypeScript 6 API under the `typescript-legacy` alias for AST
consumers. Keep Nx 24.1.1 in the private `@bthwani/nx-tools` workspace with
its supported TypeScript 6 peer. Its executable forwards to the installed Nx
CLI so existing root commands remain available.

Expo SDK 58.1.5 recommends TypeScript ~6.0.3. Exclude only TypeScript from
Expo's version recommendation in the three Expo applications. Independently
check the qualified versions and exception with the workspace tests. Requalify
on SDK or compiler upgrades, and remove the exception when Expo supports 7.1.

Verify strict peer resolution, the lockfile, all application type checks,
workspace checks, legacy fixtures, client compilation and web exports.
