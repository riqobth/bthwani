# Customer ride status updates

While the Customer has an active ride and the app is visible, refresh ride
history sequentially every 12 seconds. Pause reads during writes and while
backgrounded. Ignore late reads after a change in context. Retain the last
read on transient failure with a warning and retry the read automatically.
Stop tracking when all rides are terminal.

The synthetic browser journey verifies a failed tracking read followed by
automatic recovery and the completed status without manual refresh.
