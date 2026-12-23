# Analysis

Root cause: `mobility.captain_list_rides` and `mobility.captain_transition_ride` (last replaced in `00177_transport_vehicle_safety_holds.sql`) checked captain availability and vehicle safety holds but did not check whether the ride's pickup/drop-off service areas and cities were still active. That allowed deactivated areas or cities to remain offered to Captains and accepted, diverging from the parcel parity established in `00194`, `00195`, and `00196`.

No HTTP contract, Go handler, or sqlc signature changes are required: `captain_transition_ride` raises `40001`, which the existing transport layer maps to HTTP `409`, and `CaptainRidesPanel.tsx` already displays a conflict message directing the Captain to review the refreshed list.
