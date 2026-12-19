# Tasks

- [x] Add and test destination URL construction and eligibility.
- [x] Add explicit confirmation and failure feedback to the mission.
- [x] Verify affected types and interact with the local Web preview using synthetic addresses.
- [x] Verify the integrated Web fixture journey.
- [ ] Verify native link handoff on matching development builds.

The local Chrome preview verified cancellation and the intercepted map URL. The focused mission-history qualification passed 31 checks, including pickup and delivery directions, stale confirmation removal and recipient-name exclusion. The Captain Web export passed. Chromium could not start with sandboxing on this host, so the preview used the supported Chrome channel. No real address was sent to Google Maps.
