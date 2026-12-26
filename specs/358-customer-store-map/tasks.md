# Tasks

- [x] T001 Add the confirmed map handoff using the public Store location.
- [x] T002 Verify URL construction, preview isolation and the browser journey.
- [x] T003 Record results in issue #29.

## Verification

Customer Web export, typecheck, `check:live` and `check:fast` passed.
The focused delivery-sources journey passed 18 checks. The browser intercepted
the external map request, verified its public coordinates and verified that
cancellation made no request. The fixture also verified publication and
withdrawal. The preview disables external navigation. Native launch behavior
and physical-device appearance remain unverified.
