# Role workspace hierarchy

Owner [#29](https://github.com/riqobth/bthwani/issues/29)

The first screen should expose the action most relevant to the role. Customer
search should work from Home and immediately show results. Merchant should see
the current order queue and open pending or active work directly. Captain
should see current work and offers before availability controls. Operator
should open a useful work queue before platform metrics.

Preserve authorized reads, explicit confirmations, Arabic labels, dark mode,
keyboard access and recovery. Do not infer availability or change business
state through a presentation decision.

## Acceptance

- Search precedes promotional content and hides that content while filtering.
- Marketplace product results open the selected product in its Store. Returning
  through the app or browser restores the submitted results. An edited query
  immediately clears the obsolete result, error and loading state. A late
  response for the old query cannot restore them. Failed pages can be retried,
  and an empty next page still allows return to the previous page.
- Merchant order actions follow confirmed summary counts and recover from read
  failure. Captain work precedes availability when work exists.
- Operator initially selects store reviews when the settlement queue is empty
  and reviews exist. An operator's explicit selection is preserved.
- Verify the four rendered workspaces at narrow and wide widths with synthetic
  data, including the dark theme and error recovery. Native device visual and
  accessibility acceptance remains separate.
