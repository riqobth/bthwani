# Consistency review

- The Store owns its city selection and outside-hours policy through the
  existing availability revision and Merchant authorization.
- The order insertion guard covers discrete and measured orders. Replay is
  resolved before insertion and preserves the original receipt.
- The city selector uses active canonical city IDs. A Store without a
  binding requires selection once any city schedule is enabled.
- The Operator owns city schedules. The handler reads the public city
  projection and writes the schedule through its existing authorized route.
- The isolated SQL matrix checks the policy, ownership and stale revisions.
  The focused Merchant Web journey checks persistence and checkout behavior.
