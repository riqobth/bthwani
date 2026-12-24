# Consistency and risk analysis

The policy head and new parcel insertion serialize against the same row.
Each parcel keeps its original version, including on request replay. A later
publication cannot change eligibility or return authority for a committed
parcel. Unassigned offers omit the protected policy and parcel details.

The complete migration qualification passed 577 checks in 375 seconds.
The focused HTTP and Web journey passed 25 checks in 25 seconds before
accessibility checks were added. It exercised publication and creation races,
conflicting keys, private readback and original-version return decisions.
The Customer, Captain and Operator Web views passed scoped WCAG 2.2 AA
automated checks. The Operator dialog gained accessible field names during
review. Native source generation passed for Android and iOS. No authorized
Android device was connected for runtime verification.

The scoped TypeScript mutation sample caught 20 of 20 edits with seed 1.
This sample does not cover SQL, device behavior or provider integration.
No policy values or map providers were activated.
