# Plan

Replace the analytics read function with a forward migration. Keep the
existing count-based grouping and use stable identity for ties. Verify
mixed-currency ties against PostgreSQL.

The Fleetbase AI capability comparison at ed48e0c is recorded in #60.
The local Fleetbase core-api reporting validator at
platform/packages/core-api/src/Support/Reporting/ReportQueryValidator.php
validates general report queries. BTHWANI already owns a fixed, authorized
analytics read model. Retain it and correct its ordering without introducing
a report query engine or importing reference code.
