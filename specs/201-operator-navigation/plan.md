# Plan

- `ui/navigation-groups.ts` owns section grouping. `OperatorNavigation.tsx` renders groups and local section pins using separate menu key namespaces.
- `app/App.tsx` owns routes and authenticated search. `useOperatorSession.ts` owns queue read state and session transitions. Reuse the existing campaign and submission APIs.
- `features/dashboard/OperatorPanels.tsx` registers the marketing overview. `MarketingOverview.tsx` reads authorized campaign and result data independently. `MarketingPanel.tsx` reads the campaign filter and `PromotionsPanel.tsx` hides stale tables on failure.
- Update the shared browser navigation helper and existing search labels. Add grouping and browser journey checks.

## Verification

Check unique section membership, icon mappings, matching panel keys, Arabic search normalization, pin persistence, active selection, compact navigation, campaign search request counts, and coupon failure followed by retry. Verify session expiry and denied reads through controlled responses. Run Operator type checking and the applicable local checks. No API permission or migration changes are planned.
