# Plan

Record the suspension time on the Captain row at the active-state transition.
Use the existing Captain lock on start and write, and compare session start
against the suspension fence on every read and write. Verify reactivation
and old-session replay with the PostgreSQL location fixture.
