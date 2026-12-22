# Plan

Extend the existing Fulfillment session contract with revocation under the
order lock. Keep revocations for the delivery lifetime. Persist native intent
before network writes, recover interrupted starts by stopping the same session,
and retry scoped cleanup after connectivity returns. Verify SQL ordering,
permissions, native lifecycle failure paths and existing consumers.
