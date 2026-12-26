# Consistency review

Finance derives policy-required evidence from confirmed delivery and accepted
quote facts. Filtering happens before the cursor and page limit. Return evidence
remains available in the full history and never establishes a payable amount.
Both reads share the same active Operator authorization and evidence projection.

The dashboard opens the existing exact evidence view. It has no financial write
control. A denied or unavailable read remains visible as an error and can be
retried. Late responses cannot replace a newer read.

The SQL fixture creates synthetic newer return events to exercise the page
boundary. HTTP and client validation reject unsupported filters and returned
rows in the filtered response. The real Web journey covers delivery, physical
return, failure, recovery and exact navigation.
