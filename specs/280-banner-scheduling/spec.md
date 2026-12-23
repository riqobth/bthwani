# Banner publication windows

An Operator can set or clear a banner's optional start and end instants.
Published banners appear from the inclusive start until the exclusive end.
Drafts and archived banners remain invisible. Store eligibility still applies.
The content owner validates the window and revision atomically. An uncertain
write is resolved by reading the Operator list before retrying.
