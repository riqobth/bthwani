# Passenger ride journey recovery

The local preview gateway forwards mobility and logistics requests to the API.
Customer ride history distinguishes an unavailable response from an empty
history and provides a retry. When a ride request response is lost, the
Customer reads back history and asks the user to review it before retrying.
No write is automatically replayed.

The focused browser journey exercises an unavailable history, recovery, a
committed request with a lost response, Captain transitions and Customer
completion readback. It uses isolated synthetic preview accounts.
