# Browse Customer orders in bounded pages

Owner: [Store Order lifecycle #52](https://github.com/riqobth/bthwani/issues/52).

The Customer selects all, in-progress, or past orders before the read. The
server returns at most 20 owned orders newest-first, and the next page
continues below a stable order ID. The Customer can go one page back or reset
to the newest results. Individual receipts keep their independent read path.

- Select IDs and status before reading full line and payment projections.
- Never return another Customer's orders; a numeric cutoff is only a boundary
  on the caller's own results and does not reveal whose ID was supplied.
- Newer orders must not shift subsequent pages. An empty page is a successful
  read, not a failed request. Old page responses cannot replace a newer filter.
- Page navigation does not reload wallet, addresses, or checkout data. Keep
  the legacy base list and receipt API shapes intact for earlier clients.
