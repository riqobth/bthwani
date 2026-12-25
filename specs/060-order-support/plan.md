# Plan
Spec Kit templates and local CLI initialized in an isolated workspace. Graphify's code-only analysis of identity and order communication found the existing linked identity and private order boundary. Add a support-owned journal and use the existing identity and order records for authorization. Reuse the product UI and API client conventions.

The local UI uses the existing BTHWANI tokens, semantic controls and Arabic
labels. Design review used the design-system, UI/UX Pro Max and brand skills
with a narrow Web viewport. The support inbox follows message activity so
older cases return to the top when a reply arrives. Migrations 83 and 84
retain the support journal and its scoped command boundary.

Customer support retains the selected case and draft in session memory using
the verified person ID and client scope. Re-read the case or order after the
foreground return before showing the draft. Fence late reads and writes with
the lifecycle generation and retain an uncertain command for explicit retry.

Decode each support response into its contract type, reject unknown fields,
validate the write intent and serialize only that validated projection.
