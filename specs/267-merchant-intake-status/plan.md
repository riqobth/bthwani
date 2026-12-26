# Plan

Present existing Store facts in the Merchant overview. Reuse settings
navigation for repairs and refresh the existing authorized reads. Verify
independent blockers and real Merchant navigation.

Keep the overview's read snapshot independent of editable workspace state.
Revalidate on entry, explicit refresh and while visible. Refresh the workspace
before following a repair action and preserve unsaved profile edits.
Reuse the authorized stock-review catalogue read to identify the absence of
enabled offers. Keep payment and location validation at their owning domains.

Read publication and availability independently. Show confirmed repair actions
when the other read fails, and require both reads before indicating readiness.

The bounded intake test covers all combinations of the three profile stages,
missing reads and the availability flags. The 100x mutation run caught five
of eight sampled edits. The three surviving edits only change TypeScript type
arguments. Node removes those before execution, and the TypeScript check
validates them separately.
