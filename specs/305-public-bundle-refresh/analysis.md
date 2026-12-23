# Consistency review

The existing Store experience is keyed by Store and already prevents cross-Store state reuse. The defect concerns publication withdrawal while the same Store remains open. The existing public Catalogue query owns eligibility and aggregate shared-stock capacity. The view only refreshes that query and never writes stock or publication.

The read generation fences late results after backgrounding and cleanup. Failed reads discard the displayed page set and expose retry. Requested pages are refreshed in cursor order. Browser qualification covers withdrawal, foreground read failure and retry. Native lifecycle behavior still requires device qualification.
