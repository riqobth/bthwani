# Consistency analysis

- Mobility and Logistics each own their scoped history query. Active requests remain visible independently of the terminal cursor.
- The HTTP contract limits terminal pages to 20 and supports exact ID lookup. The client validates ordering, cursor bounds and separation.
- Customer polling retains loaded history and resolves older active requests that finish outside the first page. Search and page failures remain retryable.
- The first migration was applied to the synthetic preview before its aggregate ordering defect was found. The forward migration corrects both domain reads while preserving applied history.
- Existing unpaged endpoints remain for compatible consumers. Device acceptance and independent review remain outside this evidence.
