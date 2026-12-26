# Order conversations

Owner: [Communications #59](https://github.com/riqobth/bthwani/issues/59).

An ordering Customer and the currently authorized Merchant can exchange
plain-text messages on their order. Read history remains available to these
actors after closure. Sending is available while the order is pending, accepted
or ready. This does not grant access to Captain location, contact details,
payment, refunds or custody actions.

- Check current identity and Store grant at every read and write. An absent
  order and an unauthorized order have the same response.
- Retry the same message identity and text after an uncertain response. A
  conflicting reuse fails. Never silently send a second message.
- Read bounded history newest-first using an exclusive message ID cursor.
  Show failures distinctly from an empty conversation.

An uncertain command is retained in memory for the current authenticated
session across board refreshes. Message text is not stored on the device.
After a full application restart, the actor must inspect the conversation
before sending again.

## Draft recovery across views

Order conversation drafts and uncertain sends remain in memory when the same
verified account opens an order from history or its receipt. Keys include the
authorized identity, Store context and order. Logout and denied access clear
the retained content. A retry uses the original request identity.
