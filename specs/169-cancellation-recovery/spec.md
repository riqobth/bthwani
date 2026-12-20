# Customer cancellation recovery

When a ride or parcel cancellation response is lost, read the authorized Customer history and confirm cancellation only when its stored state is cancelled. Otherwise show the current state and explain that cancellation remains unconfirmed. If readback fails, require a refresh before another cancellation. Never automatically repeat the write.
