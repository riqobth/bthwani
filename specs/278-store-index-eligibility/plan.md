# Plan

Persist an independent, owner-scoped search preference with revision checks.
Keep the marketplace consent and direct publication rules unchanged. Project
search eligibility only for published Stores and return the shared metadata
in the public detail response.

Render the Customer Expo export's initial Store HTML using an HTML parser.
Use a configured, trusted Customer Web origin for canonical links and
no-store responses for immediate revocation. React consumes the same
metadata and removes the initial tags when it takes over. Verify owner scope,
independent preferences, replay, draft denial, malformed data and navigation.

Production hosting must route the canonical Store path to the HTML handler
and configure the Customer export and public HTTPS origin. Search-engine
recrawl and ranking remain outside local acceptance.
