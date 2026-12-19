# Customer location privacy

Location display must be scoped to the current Customer session and order. Hide expired points while a refresh is pending and clear them when tracking closes or the application backgrounds.

Filtering an order out of Customer history closes its location view and stops refreshing its coordinates. Clearing the search does not resume tracking; the Customer must reopen it. Order content and drafts remain separate from location tracking.
