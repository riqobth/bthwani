package queries

import (
	"context"

	"github.com/jackc/pgx/v5/pgtype"
)

const captainTransitionRideWithVehicle = `-- name: CaptainTransitionRideWithVehicle :one
SELECT mobility.captain_transition_ride_with_vehicle(
    $1::uuid, $2::bigint, $3::bigint, $4::text, $5::bigint, $6::bigint, $7::bigint
)::jsonb AS ride
`

type CaptainTransitionRideWithVehicleParams struct {
	Subject           pgtype.UUID
	TargetID          int64
	ExpectedRevision  int64
	Action            string
	VehicleID         pgtype.Int8
	SelectionRevision pgtype.Int8
	IdentityRevision  pgtype.Int8
}

func (q *Queries) CaptainTransitionRideWithVehicle(ctx context.Context, arg CaptainTransitionRideWithVehicleParams) ([]byte, error) {
	row := q.db.QueryRow(ctx, captainTransitionRideWithVehicle,
		arg.Subject, arg.TargetID, arg.ExpectedRevision, arg.Action,
		arg.VehicleID, arg.SelectionRevision, arg.IdentityRevision,
	)
	var ride []byte
	err := row.Scan(&ride)
	return ride, err
}
