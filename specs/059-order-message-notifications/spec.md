# Unread order messages

Owner: [Communications #59](https://github.com/riqobth/bthwani/issues/59).

Customers and authorized Merchants can find orders with unread messages.
Opening a conversation does not mark it read automatically. The reader can
explicitly mark through the newest message displayed on the first page.
New messages arriving concurrently remain unread. Each role has its own
read position, and revoked Store access removes the corresponding inbox.

The inbox is bounded and ordered by the latest unread message ID. Paging
never changes read positions or order state. A failed read is distinct from
an empty inbox. No push, email, contact data or financial action is involved.

An open conversation clears its displayed messages when the application
leaves the foreground. Returning requires a fresh authorized read. A draft
may remain in the current session and is cleared when access is denied.

Open notification histories recheck current authorization while visible.
Failed reads hide prior entries, and foreground recovery requires a fresh read.
